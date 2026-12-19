import CryptoKit
import Foundation
import Network
import SwiftUI

/// Un appareil vu par `xcrun devicectl list devices`.
struct Device: Identifiable, Hashable {
    /// UDID de l'appareil : c'est la valeur attendue par les scripts dans `DEVICE`.
    let id: String
    let name: String
    let model: String
    let wired: Bool

    var label: String { "\(name) (\(model)\(wired ? ", câble" : ""))" }
}

/// Résultat d'une commande lancée pour interroger l'appareil.
private struct ToolResult {
    let status: Int32
    let output: String
}

/// État de l'app Mac : appareil choisi, transfert en cours, bilan.
///
/// L'app ne connaît pas le protocole d'échange avec l'iPhone : elle exécute `restore.sh` et
/// `export.sh`, copiés dans son bundle à la compilation, et lit ce qu'ils affichent.
@MainActor
final class Transfer: ObservableObject {
    enum Kind { case export, restore }
    /// Liaison avec l'iPhone : le Wi-Fi (sans Xcode) ou le câble (devicectl, fourni avec Xcode).
    enum Link: String { case wifi, cable }
    enum Phase { case idle, running, finished, stopped, failed }

    // Liaison
    @Published var link: Link = Link(rawValue: UserDefaults.standard.string(forKey: "liaison") ?? "") ?? .wifi {
        didSet {
            guard oldValue != link else { return }
            defaults.set(link.rawValue, forKey: "liaison")
            refresh()
        }
    }

    // Wi-Fi
    @Published var peers: [String] = []
    @Published var selectedPeer: String = "" { didSet { if oldValue != selectedPeer { wifiOK = false; wifiHint() } } }
    @Published var code: String = "" { didSet { if oldValue != code { wifiOK = false } } }
    @Published var wifiMessage = "Recherche de l'iPhone sur le réseau…"
    @Published var wifiOK = false
    @Published var checking = false
    private var browser: NWBrowser?
    private var browserDenied = false

    // Appareil (câble)
    @Published var devices: [Device] = []
    @Published var selectedDevice: String = "" { didSet { if oldValue != selectedDevice { deviceChanged() } } }
    @Published var bundleID: String = ""
    @Published var deviceMessage = "Recherche de l'iPhone…"
    @Published var deviceOK = false
    @Published var refreshing = false

    // Transfert
    @Published var phase: Phase = .idle
    @Published var kind: Kind = .export
    @Published var folder: String = ""
    @Published var status = ""
    @Published var progress: Double?
    @Published var counts: [(String, Int)] = []
    @Published var log: [String] = []
    /// Reprendre une restauration interrompue : les lots déjà terminés pour ce dossier sont sautés.
    @Published var resume = true

    private var process: Process?
    private var activity: NSObjectProtocol?
    private var pending = ""
    private var stopRequested = false

    // Compteurs alimentés par la sortie des scripts
    private var lotsTotal = 0
    private var lotsDone = 0
    private var lotsSkipped = 0
    private var photos = 0, livePhotos = 0, videos = 0, duplicates = 0, failures = 0, ignored = 0
    private var received = 0
    private var libraryTotal: Int?
    private var alreadyReceived = 0
    private var exportLimit = 0

    private let defaults = UserDefaults.standard
    private var autoStarted = false

    var canStart: Bool {
        guard phase != .running else { return false }
        switch link {
        case .wifi: return wifiOK && !selectedPeer.isEmpty
        case .cable: return deviceOK && !selectedDevice.isEmpty && !bundleID.isEmpty
        }
    }

    // MARK: - Wi-Fi

    /// Écoute en continu les iPhone qui annoncent PhotoRestore sur le réseau local.
    private func startBrowsing() {
        browser?.cancel()
        browserDenied = false
        let browser = NWBrowser(for: .bonjour(type: NetTransport.serviceType, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let names = results.compactMap { result -> String? in
                if case .service(let name, _, _, _) = result.endpoint { return name }
                return nil
            }.sorted()
            Task { @MainActor in self?.peersChanged(names) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            var denied = false
            if case .waiting(let error) = state, case .dns = error { denied = true }
            if case .failed = state { denied = true }
            Task { @MainActor in
                self?.browserDenied = denied
                self?.wifiHint()
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        wifiHint()
    }

    private func peersChanged(_ names: [String]) {
        peers = names
        if !names.contains(selectedPeer) {
            let last = defaults.string(forKey: "dernierIphoneWifi") ?? ""
            selectedPeer = names.contains(last) ? last : (names.count == 1 ? names[0] : "")
        }
        if !names.contains(selectedPeer) { wifiOK = false }
        wifiHint()
    }

    /// Message d'aide tant que le code n'est pas vérifié.
    private func wifiHint() {
        guard !wifiOK, !checking else { return }
        if browserDenied {
            wifiMessage = "macOS bloque l'accès au réseau local : autorise PhotoRestore dans Réglages Système > Confidentialité et sécurité > Réseau local, puis actualise."
        } else if peers.isEmpty {
            wifiMessage = "Aucun iPhone trouvé. Ouvre PhotoRestore sur l'iPhone, sur le même Wi-Fi que ce Mac, et accepte l'accès au réseau local s'il le demande."
        } else if selectedPeer.isEmpty {
            wifiMessage = "Plusieurs iPhone ont PhotoRestore ouverte : choisis celui à utiliser."
        } else {
            wifiMessage = "Saisis le code affiché par PhotoRestore sur l'iPhone, puis clique sur Vérifier."
        }
    }

    /// Vérifie le code saisi en ouvrant une connexion chiffrée vers l'iPhone.
    func checkCode() {
        guard !checking, !selectedPeer.isEmpty else { return }
        guard NetTransport.normalize(code).count == 8 else {
            wifiOK = false
            wifiMessage = "Le code fait 8 caractères, comme ABCD-2345 : recopie celui affiché sur l'iPhone."
            return
        }
        checking = true
        wifiMessage = "Vérification du code…"
        let peer = selectedPeer, code = code
        Task {
            let result = await NetClient.check(peer: peer, code: code)
            checking = false
            guard peer == selectedPeer, code == self.code else { return }
            switch result {
            case .ok:
                wifiOK = true
                defaults.set(peer, forKey: "dernierIphoneWifi")
                wifiMessage = "Prêt. Garde PhotoRestore ouverte au premier plan sur l'iPhone, écran allumé."
            case .badCode:
                wifiOK = false
                wifiMessage = "Code refusé par l'iPhone. Recopie le code affiché par PhotoRestore : il change à chaque lancement de l'app."
            case .unreachable(let detail):
                wifiOK = false
                wifiMessage = "L'iPhone ne répond pas (\(detail)). Vérifie que PhotoRestore y est ouverte au premier plan et qu'il est sur le même Wi-Fi."
            }
            autoStartIfAsked()
        }
    }

    // MARK: - Appareil

    /// Relit la liste des appareils, puis cherche l'app PhotoRestore sur celui qui est choisi.
    func refresh() {
        applyAutoLink()
        guard link == .cable else {
            startBrowsing()
            return
        }
        browser?.cancel()
        browser = nil
        guard !refreshing else { return }
        refreshing = true
        Task {
            await loadDevices()
            await inspectDevice()
            refreshing = false
            autoStartIfAsked()
        }
    }

    private func loadDevices() async {
        guard await Self.run(["--find", "devicectl"]).status == 0 else {
            devices = []
            deviceOK = false
            deviceMessage = "Xcode est introuvable : l'outil devicectl, fourni avec Xcode, sert à parler à l'iPhone. Installe Xcode depuis l'App Store, ouvre-le une fois, puis actualise."
            return
        }
        let file = Self.temporaryFile("appareils")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = await Self.run(["devicectl", "list", "devices", "--json-output", file.path])
        var found: [Device] = []
        if let data = try? Data(contentsOf: file),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let result = root["result"] as? [String: Any],
           let list = result["devices"] as? [[String: Any]] {
            for entry in list {
                let hardware = entry["hardwareProperties"] as? [String: Any] ?? [:]
                let properties = entry["deviceProperties"] as? [String: Any] ?? [:]
                let connection = entry["connectionProperties"] as? [String: Any] ?? [:]
                guard let udid = hardware["udid"] as? String,
                      (hardware["platform"] as? String) == "iOS",
                      (connection["pairingState"] as? String) == "paired",
                      (connection["tunnelState"] as? String) != "unavailable" else { continue }
                found.append(Device(id: udid,
                                    name: properties["name"] as? String ?? "iPhone",
                                    model: hardware["marketingName"] as? String ?? "iOS",
                                    wired: (connection["transportType"] as? String) == "wired"))
            }
        }
        devices = found.sorted { $0.name < $1.name }
        if !devices.contains(where: { $0.id == selectedDevice }) {
            let last = defaults.string(forKey: "dernierAppareil") ?? ""
            selectedDevice = devices.first(where: { $0.id == last })?.id ?? (devices.count == 1 ? devices[0].id : "")
        }
    }

    private func deviceChanged() {
        guard !refreshing else { return }
        refreshing = true
        Task {
            await inspectDevice()
            refreshing = false
        }
    }

    /// Cherche l'app PhotoRestore installée sur l'appareil choisi et vérifie qu'il est déverrouillé.
    private func inspectDevice() async {
        guard !devices.isEmpty else {
            if deviceMessage.hasPrefix("Xcode") { return }
            deviceOK = false
            deviceMessage = "Aucun iPhone détecté. Branche-le avec son câble, déverrouille-le et accepte « Faire confiance à cet ordinateur », puis actualise."
            return
        }
        guard !selectedDevice.isEmpty else {
            deviceOK = false
            deviceMessage = "Plusieurs appareils sont connectés : choisis celui à utiliser."
            return
        }
        defaults.set(selectedDevice, forKey: "dernierAppareil")
        let udid = selectedDevice

        let appsFile = Self.temporaryFile("apps")
        defer { try? FileManager.default.removeItem(at: appsFile) }
        let apps = await Self.run(["devicectl", "device", "info", "apps", "--device", udid, "--json-output", appsFile.path])
        guard udid == selectedDevice else { return }

        var installed: [String] = []
        if apps.status == 0,
           let data = try? Data(contentsOf: appsFile),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let result = root["result"] as? [String: Any],
           let list = result["apps"] as? [[String: Any]] {
            installed = list.filter { ($0["name"] as? String) == "PhotoRestore" }.compactMap { $0["bundleIdentifier"] as? String }
        }
        let saved = defaults.string(forKey: "identifiantApp.\(udid)") ?? ""

        if apps.status != 0 {
            // L'appareil ne répond pas : on garde l'identifiant connu, l'utilisateur peut aussi le saisir.
            bundleID = saved
            deviceOK = !saved.isEmpty
            deviceMessage = "L'iPhone ne répond pas. Vérifie qu'il est branché et déverrouillé, puis actualise."
            return
        }
        guard let found = installed.first(where: { $0 == saved }) ?? installed.first else {
            bundleID = saved
            deviceOK = !saved.isEmpty
            deviceMessage = "L'app PhotoRestore n'a pas été trouvée sur cet iPhone. Installe-la avec Xcode (voir le README), ou saisis son identifiant ci-dessous si elle porte un autre nom."
            return
        }
        bundleID = found
        defaults.set(found, forKey: "identifiantApp.\(udid)")
        deviceOK = true

        // État de verrouillage : simple indication, le transfert réessaie de toute façon.
        let lockFile = Self.temporaryFile("verrou")
        defer { try? FileManager.default.removeItem(at: lockFile) }
        let lock = await Self.run(["devicectl", "device", "info", "lockState", "--device", udid, "--json-output", lockFile.path])
        guard udid == selectedDevice else { return }
        var locked = false
        if lock.status == 0,
           let data = try? Data(contentsOf: lockFile),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let result = root["result"] as? [String: Any] {
            locked = (result["passcodeRequired"] as? Bool) == true
        }
        deviceMessage = locked
            ? "L'iPhone est verrouillé : déverrouille-le et ouvre PhotoRestore avant de lancer un transfert."
            : "Prêt. Garde l'iPhone déverrouillé, avec PhotoRestore ouverte au premier plan."
    }

    /// L'utilisateur a saisi l'identifiant de l'app à la main.
    func bundleIDEdited() {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !selectedDevice.isEmpty else { return }
        bundleID = trimmed
        defaults.set(trimmed, forKey: "identifiantApp.\(selectedDevice)")
        deviceOK = true
    }

    // MARK: - Transfert

    var lastExportFolder: String? { defaults.string(forKey: "dernierDossierExport") }
    var lastRestoreFolder: String? { defaults.string(forKey: "dernierDossierRestauration") }

    /// Lance `export.sh` ou `restore.sh` sur le dossier choisi.
    func start(_ kind: Kind, folder: URL, limit: Int = 0) {
        guard canStart else { return }
        let scriptName = kind == .export ? "export" : "restore"
        guard let script = Bundle.main.url(forResource: scriptName, withExtension: "sh") else {
            phase = .failed
            status = "Le script \(scriptName).sh est absent de l'app : recompile-la depuis le dépôt complet."
            return
        }

        self.kind = kind
        self.folder = folder.path
        defaults.set(folder.path, forKey: kind == .export ? "dernierDossierExport" : "dernierDossierRestauration")
        log = []
        pending = ""
        stopRequested = false
        lotsDone = 0; lotsSkipped = 0
        photos = 0; livePhotos = 0; videos = 0; duplicates = 0; failures = 0; ignored = 0
        received = 0; libraryTotal = nil; alreadyReceived = 0; exportLimit = limit
        progress = nil

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        switch link {
        case .cable:
            environment["DEVICE"] = selectedDevice
            environment["BUNDLE_ID"] = bundleID
            environment["PHOTORESTORE_TRANSPORT"] = nil
        case .wifi:
            // Les scripts appellent ce même binaire, en mode `--copy`, à la place de devicectl.
            environment["PHOTORESTORE_TRANSPORT"] = "network"
            environment["PHOTORESTORE_COPY"] = Bundle.main.executablePath
            environment["PHOTORESTORE_PEER"] = selectedPeer
            environment["PHOTORESTORE_CODE"] = code
        }
        var arguments = [script.path]

        switch kind {
        case .export:
            status = "Demande envoyée à l'iPhone…"
            if limit > 0 { arguments += ["--limit", String(limit)] }
        case .restore:
            // Même règle que restore.sh : un lot par sous-dossier, ou le dossier lui-même s'il n'en a pas.
            let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            let lots = children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            lotsTotal = max(lots.count, 1)
            progress = 0
            status = "Préparation du premier lot…"
            // Le bundle est en lecture seule : l'état des lots terminés va dans Application Support,
            // un dossier par couple appareil + dossier source.
            guard let state = stateDirectory(for: folder) else {
                phase = .failed
                status = "Impossible de créer le dossier d'état de l'app."
                return
            }
            environment["PHOTORESTORE_STATE"] = state.path
        }
        arguments.append(folder.path)
        updateCounts()

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = arguments
        task.environment = environment
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let text = String(decoding: data, as: UTF8.self)
            Task { @MainActor in self?.consume(text) }
        }
        task.terminationHandler = { [weak self] finished in
            let code = finished.terminationStatus
            Task { @MainActor in
                // Laisse le temps aux dernières lignes d'arriver avant d'afficher le bilan.
                try? await Task.sleep(nanoseconds: 300_000_000)
                self?.finished(code)
            }
        }
        do {
            try task.run()
        } catch {
            phase = .failed
            status = "Impossible de lancer le script : \(error.localizedDescription)"
            return
        }
        process = task
        phase = .running
        // Un transfert dure longtemps : le Mac ne doit pas se mettre en veille au milieu.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Transfert de photos avec l'iPhone")
    }

    /// Arrête le transfert. Rien n'est perdu : les scripts reprennent là où ils se sont arrêtés.
    func stop() {
        guard let process, process.isRunning else { return }
        stopRequested = true
        status = "Arrêt en cours…"
        // Le script attend souvent une copie devicectl : on arrête d'abord ses enfants.
        let killer = Process()
        killer.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        killer.arguments = ["-TERM", "-P", String(process.processIdentifier)]
        try? killer.run()
        killer.waitUntilExit()
        process.terminate()
    }

    private func finished(_ code: Int32) {
        if !pending.isEmpty { handle(line: pending); pending = "" }
        process = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        updateCounts()
        if stopRequested {
            phase = .stopped
            status = "Arrêté. Relance la même action sur le même dossier pour reprendre."
        } else if code == 0 {
            phase = .finished
            progress = 1
            status = kind == .export
                ? "Export terminé dans \(folder)."
                : "Restauration terminée."
        } else {
            phase = .failed
            if !status.hasPrefix("Export arrêté") && !status.hasPrefix("Code refusé") && !status.hasPrefix("iPhone «") {
                status = "Le transfert s'est arrêté sur une erreur (voir le journal). Relance la même action pour reprendre."
            }
        }
    }

    private func stateDirectory(for source: URL) -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let device = link == .cable ? selectedDevice : "wifi:" + selectedPeer
        let digest = SHA256.hash(data: Data((device + "\n" + source.standardizedFileURL.path).utf8))
        var name = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        // Sans reprise, un dossier d'état neuf : tous les lots sont renvoyés (les doublons restent sautés par l'iPhone).
        if !resume { name += "-" + String(Int(Date().timeIntervalSince1970)) }
        let directory = support.appendingPathComponent("PhotoRestore/state/\(name)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        } catch {
            return nil
        }
    }

    // MARK: - Lecture de la sortie des scripts

    private func consume(_ text: String) {
        pending += text
        while let newline = pending.firstIndex(of: "\n") {
            let line = String(pending[..<newline])
            pending = String(pending[pending.index(after: newline)...])
            handle(line: line)
        }
    }

    private func handle(line: String) {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        log.append(line)
        if log.count > 3000 { log.removeFirst(log.count - 3000) }

        var lot: String?
        var rest = line
        if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
            lot = String(line[line.index(after: line.startIndex)..<end])
            rest = String(line[line.index(after: end)...]).trimmingCharacters(in: .whitespaces)
        }

        switch kind {
        case .restore:
            guard let lot else { break }
            if rest.hasPrefix("envoi de") {
                status = "Lot \(lot) : " + rest.replacingOccurrences(of: "envoi de", with: "envoi de").components(separatedBy: "…")[0] + " vers l'iPhone…"
            } else if rest.hasPrefix("copie terminée") {
                status = "Lot \(lot) : import en cours sur l'iPhone…"
            } else if rest.hasPrefix("déjà fait") {
                lotsDone += 1
                lotsSkipped += 1
            } else if rest.hasPrefix("terminé"), let brace = rest.firstIndex(of: "{"),
                      let result = try? JSONSerialization.jsonObject(with: Data(rest[brace...].utf8)) as? [String: Any] {
                lotsDone += 1
                photos += result["photos"] as? Int ?? 0
                livePhotos += result["livePhotos"] as? Int ?? 0
                videos += result["videos"] as? Int ?? 0
                duplicates += result["duplicates"] as? Int ?? 0
                ignored += result["skipped"] as? Int ?? 0
                failures += (result["failed"] as? [Any])?.count ?? 0
                status = "Lot \(lot) terminé."
            } else if rest.hasPrefix("échec") || rest.hasPrefix("dossier introuvable") {
                status = "Lot \(lot) : \(rest)"
            }
            if lotsTotal > 0 { progress = min(1, Double(lotsDone) / Double(lotsTotal)) }

        case .export:
            if let lot {
                if rest.hasPrefix("reçu et vérifié") {
                    let numbers = Self.numbers(in: rest)
                    received += numbers.first ?? 0
                    status = "Lot \(lot) reçu et vérifié. Préparation du suivant sur l'iPhone…"
                } else if rest.contains("l'app a été relancée") {
                    status = "L'app a été relancée sur l'iPhone : la demande est renvoyée."
                } else if rest.contains("injoignable") {
                    status = "iPhone injoignable : vérifie qu'il est déverrouillé, avec PhotoRestore ouverte. Le transfert reprendra seul."
                } else if rest.contains("échec de la copie") || rest.contains("accusé de réception non envoyé") {
                    status = "Lot \(lot) : la copie a échoué, nouvel essai…"
                } else if rest.contains("impossible de récupérer") {
                    status = "Lot \(lot) : impossible de le récupérer. Rien n'est perdu, relance l'export pour reprendre."
                }
            } else if line.hasPrefix("À exporter") {
                let numbers = Self.numbers(in: line)
                libraryTotal = numbers.first
                alreadyReceived = numbers.count > 1 ? numbers[1] : 0
                status = "L'iPhone prépare les lots…"
            } else if line.hasPrefix("iPhone injoignable") {
                status = "iPhone injoignable : vérifie qu'il est déverrouillé et que PhotoRestore y est ouverte."
            } else if line.hasPrefix("Code refusé") || line.hasPrefix("iPhone «") || line.hasPrefix("Aucun iPhone") {
                status = line
                wifiOK = false
            } else if line.hasPrefix("Export arrêté par l'app") {
                status = line
            } else if line.contains("Échecs") && line.contains(":") {
                failures = Self.numbers(in: line).last ?? failures
            }
            if exportLimit > 0 {
                progress = min(1, Double(received) / Double(exportLimit))
            } else if let libraryTotal, libraryTotal > 0 {
                progress = min(1, Double(alreadyReceived + received) / Double(libraryTotal))
            }
        }
        updateCounts()
    }

    private func updateCounts() {
        switch kind {
        case .restore:
            counts = [("Lots traités", lotsDone), ("Lots à traiter", lotsTotal),
                      ("Photos", photos), ("Live Photos", livePhotos), ("Vidéos", videos),
                      ("Doublons sautés", duplicates), ("Échecs", failures)]
            if lotsSkipped > 0 { counts.insert(("Lots déjà faits, sautés", lotsSkipped), at: 2) }
            if ignored > 0 { counts.append(("Fichiers ignorés", ignored)) }
        case .export:
            counts = [("Éléments reçus", received)]
            if alreadyReceived > 0 { counts.append(("Déjà reçus auparavant", alreadyReceived)) }
            if let libraryTotal { counts.append(("Éléments à exporter au total", libraryTotal)) }
            counts.append(("Échecs", failures))
        }
    }

    private static func numbers(in text: String) -> [Int] {
        text.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
    }

    // MARK: - Lancement automatique (pour vérifier l'app sans cliquer)

    /// `-PRAutoLink wifi|cable` choisit la liaison ; en Wi-Fi, `-PRAutoCode <code>` saisit le code
    /// et le vérifie dès que l'iPhone est trouvé.
    private var autoLinkApplied = false
    private func applyAutoLink() {
        guard !autoLinkApplied else { return }
        autoLinkApplied = true
        let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        if let wanted = (arguments["PRAutoLink"] as? String).flatMap(Link.init(rawValue:)), wanted != link {
            link = wanted
        }
        guard link == .wifi, let autoCode = arguments["PRAutoCode"] as? String else { return }
        code = autoCode
        Task {
            for _ in 0..<40 where selectedPeer.isEmpty { try? await Task.sleep(nanoseconds: 250_000_000) }
            checkCode()
        }
    }

    /// `-PRAutoExport <dossier> [-PRAutoLimit N]` ou `-PRAutoRestore <dossier>` sur la ligne de
    /// commande lance l'action dès que l'iPhone est prêt. Voir CLAUDE.md.
    private func autoStartIfAsked() {
        guard !autoStarted, canStart else { return }
        if let path = defaults.volatileDomain(forName: UserDefaults.argumentDomain)["PRAutoExport"] as? String {
            autoStarted = true
            let limit = Int(defaults.volatileDomain(forName: UserDefaults.argumentDomain)["PRAutoLimit"] as? String ?? "") ?? 0
            start(.export, folder: URL(fileURLWithPath: path), limit: limit)
        } else if let path = defaults.volatileDomain(forName: UserDefaults.argumentDomain)["PRAutoRestore"] as? String {
            autoStarted = true
            start(.restore, folder: URL(fileURLWithPath: path))
        }
    }

    // MARK: - Outils

    private static func temporaryFile(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("photorestore-\(name)-\(UUID().uuidString).json")
    }

    /// Lance `xcrun` avec ces arguments et attend la fin, sans bloquer l'interface.
    private static func run(_ arguments: [String]) async -> ToolResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
                task.arguments = arguments
                let pipe = Pipe()
                task.standardOutput = pipe
                task.standardError = pipe
                do {
                    try task.run()
                } catch {
                    continuation.resume(returning: ToolResult(status: -1, output: error.localizedDescription))
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                continuation.resume(returning: ToolResult(status: task.terminationStatus, output: String(decoding: data, as: UTF8.self)))
            }
        }
    }
}
