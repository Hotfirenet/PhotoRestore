import Foundation
import Photos

/// Métadonnées d'un lot exporté, écrites dans `<lot>/photorestore.json`.
/// À l'import, ce fichier permet de remettre les dates, les favoris et les albums.
struct LotMetadata: Codable {
    static let fileName = "photorestore.json"

    var version = 1
    var items: [Item] = []

    struct Item: Codable {
        /// Identifiant de l'élément dans la photothèque d'origine (sert à reprendre un export interrompu).
        var id: String
        /// « photo », « live » ou « video ».
        var type: String
        /// Fichiers de l'élément dans le dossier du lot (image puis vidéo pour une Live Photo).
        var files: [String]
        /// Date de prise de vue, en secondes depuis 1970.
        var date: Double?
        var favorite = false
        var hidden = false
        /// Retouché sur l'iPhone : seul l'original est exporté, pas la retouche.
        var edited = false
        /// Noms des albums de l'utilisateur qui contiennent l'élément.
        var albums: [String] = []
        /// Les mêmes albums avec leurs dossiers : pour chacun, les noms des dossiers du plus haut au
        /// plus profond, puis le nom de l'album. Absent des exports d'avant la version 0.8.
        var albumPaths: [[String]] = []

        /// Albums à remettre, chacun avec son chemin de dossiers (vide pour un export ancien).
        var albumTargets: [[String]] {
            let paths = albumPaths.isEmpty ? albums.map { [$0] } : albumPaths
            // Données d'un dossier de sauvegarde, pas forcément de confiance : on borne.
            return paths.prefix(50).map { $0.prefix(11).map { String($0.prefix(200)) } }.filter { !$0.isEmpty && !$0.contains("") }
        }
    }
}

extension LotMetadata {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
    }
}

extension LotMetadata.Item {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        files = try c.decodeIfPresent([String].self, forKey: .files) ?? []
        date = try c.decodeIfPresent(Double.self, forKey: .date)
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        edited = try c.decodeIfPresent(Bool.self, forKey: .edited) ?? false
        albums = try c.decodeIfPresent([String].self, forKey: .albums) ?? []
        albumPaths = try c.decodeIfPresent([[String]].self, forKey: .albumPaths) ?? []
    }
}

/// Un export en cours, demandé par `export.sh`.
///
/// Rien ici ne grossit avec le contenu des photos : la photothèque est parcourue par un curseur sur
/// le résultat de la requête PhotoKit (chargé à la demande), et les seules listes gardées en mémoire
/// sont des identifiants (ceux que le Mac a déjà reçus).
struct ExportJob {
    var runId: String
    var prefix: String
    /// Numéro du prochain lot.
    var number: Int
    var maxBytes: Int64
    var maxItems: Int
    /// Photothèque, de l'élément le plus ancien au plus récent.
    var assets: PHFetchResult<PHAsset>
    var cursor = 0
    /// Identifiants que le Mac a déjà reçus et vérifiés.
    var done: Set<String>
    /// Éléments écartés d'un lot parce que leur nom y était déjà pris : ils passent en tête du suivant.
    var deferred: [String] = []
    /// Lot déposé dans `export/out`, que le Mac n'a pas encore confirmé avoir reçu.
    var pending: String?
    /// Vrai quand le lot en attente est le dernier.
    var finished = false
    /// Photos et vidéos de la photothèque.
    var library = 0
    /// Parmi elles, celles que le Mac avait déjà au début de cet export.
    var before = 0
    /// Éléments à traiter pendant cet export.
    var total = 0
    var exported = 0
    var failed = 0
    var processed: Int { exported + failed }
    /// Éléments du lot en attente : préparés, mais pas encore confirmés par le Mac.
    var pendingCount = 0
    /// Moment où le lot en attente a été prêt.
    var pendingSince = Date()
    /// Ce que le Mac a réellement reçu, exports précédents compris : c'est le nombre qu'il affiche lui aussi.
    var received: Int { before + exported - pendingCount }
    /// Avancement à l'écran, dans les mêmes unités que le Mac (photothèque entière, déjà reçus compris).
    var shownDone: Int { before + processed }
    var shownTotal: Int { before + total }
}

/// Dernier signe de vie du Mac par le Wi-Fi, noté par le serveur de fichiers.
enum MacPresence {
    private static var bytes: Int64 = 0
    /// Octets envoyés au Mac depuis le lancement : montre qu'un lot est en train de partir.
    static func served(_ count: Int) {
        lock.lock(); bytes += Int64(count); lock.unlock()
    }
    static var servedBytes: Int64 {
        lock.lock(); defer { lock.unlock() }
        return bytes
    }

    private static let lock = NSLock()
    private static var last = Date.distantPast
    static func touch() { lock.lock(); last = Date(); lock.unlock() }
    static var lastSeen: Date { lock.lock(); defer { lock.unlock() }; return last }
}

/// Ce que l'écran doit afficher après une étape d'export.
struct ExportStatus {
    var line: String
    var exported: Int
    /// Faux quand l'export est terminé.
    var active: Bool
    /// Vrai si l'étape a fait avancer l'export : inutile d'attendre avant la suivante.
    var worked: Bool
}

/// État partagé entre l'écriture d'une ressource et son chien de garde.
private final class WriteState: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date()
    private var failure: Error?
    private var resumed = false

    func touch() { lock.lock(); last = Date(); lock.unlock() }
    func fail(_ error: Error) { lock.lock(); if failure == nil { failure = error }; lock.unlock() }
    var error: Error? { lock.lock(); defer { lock.unlock() }; return failure }
    var idle: TimeInterval { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(last) }
    var isResumed: Bool { lock.lock(); defer { lock.unlock() }; return resumed }
    /// Garantit que la continuation n'est reprise qu'une fois.
    func once(_ body: () -> Void) {
        lock.lock()
        let first = !resumed
        resumed = true
        lock.unlock()
        if first { body() }
    }
}

struct ExportError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

// MARK: - Export vers le Mac
//
// Protocole (voir CLAUDE.md), tout dans Documents/export :
//   status           écrit par l'app : identifiant de l'export en cours, ou « idle ». Permet au Mac de voir
//                    que l'app a été relancée et a oublié l'export ;
//   request          envoyé par le Mac : « #id », « #prefix », « #first », « #limit », « #max », « #count », « #since »,
//                    puis une ligne « done<TAB>identifiant » par élément déjà reçu ;
//   out/<lot>/       fichiers d'origine du lot et son photorestore.json ;
//   out/<lot>.ready  écrit en dernier par l'app : « #id », « #end », « #library », « #before », puis
//                    « file », « asset », « failed » ;
//   out/<lot>.ack    envoyé par le Mac quand le lot est reçu et vérifié : l'app le supprime et prépare le suivant.
// Un seul lot est présent à la fois, pour ne pas remplir l'iPhone.
extension Worker {
    private var exportDir: URL { docs.appendingPathComponent("export", isDirectory: true) }
    private var outDir: URL { exportDir.appendingPathComponent("out", isDirectory: true) }

    /// Place libre à laisser sur l'iPhone pendant un export.
    private static let freeSpaceMargin: Int64 = 500 * 1024 * 1024
    /// Délai sans recevoir un octet au bout duquel on abandonne un élément (original resté dans iCloud
    /// et réseau absent, par exemple). L'élément est noté en échec et l'export continue.
    private static let stallTimeout: TimeInterval = 120
    /// Délai sans signe du Mac (ni accusé de réception, ni échange Wi-Fi) au bout duquel un lot prêt est
    /// abandonné pour rendre sa place à l'iPhone. Large : par câble, on ne voit pas le Mac copier.
    /// `-PRAbandonSeconds N` au lancement le raccourcit : sert aux essais.
    private static let abandonTimeout: TimeInterval = {
        #if DEBUG
        let seconds = UserDefaults.standard.double(forKey: "PRAbandonSeconds")
        if seconds > 0 { return seconds }
        #endif
        return 15 * 60
    }()

    private func freeSpace() -> Int64 {
        let values = try? docs.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }

    private static func exportFetchOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        options.includeAssetSourceTypes = [.typeUserLibrary]
        return options
    }

    private func writeStatus(_ text: String) {
        try? fm.createDirectory(at: exportDir, withIntermediateDirectories: true)
        try? text.data(using: .utf8)?.write(to: exportDir.appendingPathComponent("status"), options: .atomic)
    }

    /// Au lancement de l'app : aucun export n'est en cours, et ce qui traînait n'a plus de propriétaire.
    func prepareExport() {
        try? fm.removeItem(at: outDir)
        try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        writeStatus("idle\n")
    }

    func hasExportRequest() -> Bool { fm.fileExists(atPath: exportDir.appendingPathComponent("request").path) }

    /// Demande refusée par l'utilisateur : on l'efface, le Mac restera en attente.
    func dropExportRequest() { try? fm.removeItem(at: exportDir.appendingPathComponent("request")) }

    /// Fait avancer l'export d'un cran. Renvoie nil s'il n'y a aucun export en cours.
    func exportStep(progress: @Sendable (Int, Int) async -> Void) async -> ExportStatus? {
        let requestURL = exportDir.appendingPathComponent("request")
        if fm.fileExists(atPath: requestURL.path) {
            startExport(requestURL)
            if let job = exportJob, job.pending == nil {
                return ExportStatus(line: String(localized: "Export: \(job.total) items to send to the Mac…"), exported: job.received, active: true, worked: true)
            }
        }
        guard var job = exportJob else { return nil }

        if let pending = job.pending {
            let ackURL = outDir.appendingPathComponent(pending + ".ack")
            guard let text = try? String(contentsOf: ackURL, encoding: .utf8), text.contains(job.runId) else {
                // Le Mac ne vient plus : on libère la place du lot au lieu de le garder indéfiniment.
                // Rien n'est perdu, le Mac renverra sa demande en voyant que l'export n'est plus en cours.
                let lastSign = max(job.pendingSince, MacPresence.lastSeen)
                if Date().timeIntervalSince(lastSign) > Self.abandonTimeout {
                    try? fm.removeItem(at: outDir)
                    try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
                    exportJob = nil
                    writeStatus("idle\n")
                    log("Export abandonné : le Mac n'est pas venu chercher le lot \(pending) en \(Int(Self.abandonTimeout / 60)) min, place libérée")
                    return ExportStatus(line: String(localized: "Export paused: the Mac stopped fetching. Run the export again on the Mac to resume."),
                                        exported: job.received, active: false, worked: false)
                }
                return ExportStatus(line: String(localized: "Export: batch \(pending) ready, waiting for the Mac…"),
                                    exported: job.received, active: true, worked: false)
            }
            for name in [pending, pending + ".ready", pending + ".ack"] {
                try? fm.removeItem(at: outDir.appendingPathComponent(name))
            }
            job.pending = nil
            job.pendingCount = 0
            if job.finished {
                exportJob = nil
                writeStatus("idle\n")
                log("Export terminé : \(job.exported) éléments envoyés, \(job.failed) échecs")
                return ExportStatus(line: String(localized: "Export finished: \(job.exported) items sent, \(job.failed) failures."),
                                    exported: job.received, active: false, worked: true)
            }
            exportJob = job
        }

        await buildLot(progress: progress)
        guard let job = exportJob else { return nil }
        let pending = job.pending ?? ""
        return ExportStatus(line: String(localized: "Export: batch \(pending) ready, waiting for the Mac…"),
                            exported: job.received, active: true, worked: true)
    }

    /// Lit la demande du Mac et compte ce qui reste à exporter.
    private func startExport(_ requestURL: URL) {
        var runId = ""
        var prefix = "export"
        var first = 1
        var limit = 0
        var maxBytes: Int64 = 1024 * 1024 * 1024
        var maxItems = 500
        var since: Double?
        var done = Set<String>()
        if let text = try? String(contentsOf: requestURL, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }
                switch parts[0] {
                case "#id": runId = parts[1]
                case "#prefix": prefix = parts[1].filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
                case "#first": first = max(1, Int(parts[1]) ?? 1)
                case "#limit": limit = max(0, Int(parts[1]) ?? 0)
                case "#max": maxBytes = max(1, Int64(parts[1]) ?? maxBytes)
                case "#since": since = Double(parts[1])
                case "#count": maxItems = max(1, Int(parts[1]) ?? maxItems)
                case "done": done.insert(parts[1])
                default: break
                }
            }
        }
        try? fm.removeItem(at: requestURL)
        // Une nouvelle demande remplace l'export précédent : ce qui traînait dans out/ n'a pas été confirmé
        // par le Mac et sera donc exporté à nouveau.
        try? fm.removeItem(at: outDir)
        try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        exportJob = nil
        guard !runId.isEmpty else {
            log("Demande d'export illisible, ignorée")
            return
        }
        if prefix.isEmpty { prefix = "export" }
        writeStatus(runId + "\n")

        // Ordre stable d'un export à l'autre : par date de prise de vue.
        let options = Self.exportFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        if let since {
            options.predicate = NSPredicate(format: "creationDate >= %@", Date(timeIntervalSince1970: since) as NSDate)
        }
        let authorized = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized
        let assets = authorized ? PHAsset.fetchAssets(with: options) : PHFetchResult<PHAsset>()
        var job = ExportJob(runId: runId, prefix: prefix, number: first, maxBytes: maxBytes, maxItems: maxItems,
                            assets: assets, done: done)
        guard authorized else {
            // Sans accès complet l'app ne peut rien lire : on le dit au Mac au lieu de le laisser attendre.
            let name = lotName(job)
            writeReady(name: name, job: job, end: true, lines: [],
                       error: String(localized: "The app does not have full access to photos (Settings > PhotoRestore > Photos)."))
            job.pending = name
            job.pendingSince = Date()
            job.finished = true
            exportJob = job
            log("Export refusé : accès complet aux photos non accordé")
            return
        }

        // Un seul passage, qui ne lit que le type et l'identifiant de chaque élément.
        var library = 0
        var before = 0
        assets.enumerateObjects { asset, _, _ in
            autoreleasepool {
                guard asset.mediaType == .image || asset.mediaType == .video else { return }
                library += 1
                if done.contains(asset.localIdentifier) { before += 1 }
            }
        }
        job.library = library
        job.before = before
        job.total = library - before
        if limit > 0 { job.total = min(job.total, limit) }
        exportJob = job
        log("Export demandé : \(library) éléments dans la photothèque, \(before) déjà reçus par le Mac, \(job.total) à envoyer")
    }

    /// Élément suivant à exporter : d'abord ceux reportés du lot précédent, puis la suite de la photothèque.
    private func nextAsset(_ job: inout ExportJob, carried: inout [String]) -> PHAsset? {
        while !carried.isEmpty {
            let id = carried.removeFirst()
            if let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: Self.exportFetchOptions()).firstObject {
                return asset
            }
        }
        while job.cursor < job.assets.count {
            let asset = job.assets.object(at: job.cursor)
            job.cursor += 1
            if (asset.mediaType == .image || asset.mediaType == .video), !job.done.contains(asset.localIdentifier) {
                return asset
            }
        }
        return nil
    }

    /// Albums créés par l'utilisateur qui contiennent l'élément, chacun précédé de ses dossiers.
    private func userAlbumPaths(of asset: PHAsset) -> [[String]] {
        var paths: [[String]] = []
        PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil).enumerateObjects { collection, _, _ in
            guard collection.assetCollectionSubtype == .albumRegular,
                  let title = collection.localizedTitle, !title.isEmpty else { return }
            let path = self.folders(of: collection) + [title]
            if !paths.contains(path) { paths.append(path) }
        }
        return paths
    }

    /// Dossiers qui contiennent un album, du plus haut au plus profond. Gardé en mémoire par album :
    /// la question est posée pour chaque élément.
    private func folders(of album: PHAssetCollection) -> [String] {
        if let known = folderCache[album.localIdentifier] { return known }
        var names: [String] = []
        var current: PHCollection = album
        for _ in 0..<10 {
            guard let parent = PHCollectionList.fetchCollectionListsContaining(current, options: nil).firstObject,
                  parent.collectionListType == .folder, let title = parent.localizedTitle, !title.isEmpty else { break }
            names.insert(title, at: 0)
            current = parent
        }
        folderCache[album.localIdentifier] = names
        return names
    }

    private func lotName(_ job: ExportJob) -> String {
        "\(job.prefix)-\(String(format: "%04d", job.number))"
    }

    /// Nom de fichier sans séparateur de chemin ni caractère de contrôle.
    private static func safeName(_ name: String) -> String {
        let cleaned = name.map { ch -> Character in
            (ch == "/" || ch == ":" || ch.isNewline || ch == "\t") ? "_" : ch
        }
        let result = String(cleaned).trimmingCharacters(in: .whitespaces)
        return (result.isEmpty || result.hasPrefix(".")) ? "fichier" + result : result
    }

    /// Écrit une ressource dans un fichier, au fil de l'eau : les données arrivent par morceaux et vont
    /// directement sur le disque, jamais en mémoire en entier. Un original resté dans iCloud est téléchargé ;
    /// si plus rien n'arrive pendant `stallTimeout`, la demande est annulée et l'élément noté en échec.
    private func write(_ resource: PHAssetResource, to url: URL) async throws {
        guard fm.createFile(atPath: url.path, contents: nil) else {
            throw ExportError(message: "impossible de créer le fichier")
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        let state = WriteState()
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        options.progressHandler = { _ in state.touch() }
        let manager = PHAssetResourceManager.default()
        let timeout = Self.stallTimeout

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let request = manager.requestData(for: resource, options: options, dataReceivedHandler: { data in
                state.touch()
                guard state.error == nil else { return }
                do { try handle.write(contentsOf: data) } catch { state.fail(error) }
            }, completionHandler: { error in
                if let error { state.fail(error) }
                state.once {
                    if let failure = state.error { continuation.resume(throwing: failure) } else { continuation.resume() }
                }
            })
            Task.detached {
                while !state.isResumed {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if state.isResumed { return }
                    if state.error == nil, state.idle > timeout {
                        state.fail(ExportError(message: "aucune donnée reçue pendant \(Int(timeout)) s (original dans iCloud et réseau absent ?)"))
                    }
                    if let failure = state.error {
                        manager.cancelDataRequest(request)
                        state.once { continuation.resume(throwing: failure) }
                        return
                    }
                }
            }
        }
    }

    /// Écrit dans `export/out/<lot>` les originaux des prochains éléments, puis le fichier `.ready`.
    private func buildLot(progress: @Sendable (Int, Int) async -> Void) async {
        guard var job = exportJob else { return }
        let name = lotName(job)
        let dir = outDir.appendingPathComponent(name, isDirectory: true)
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var lines: [String] = []
        var metadata = LotMetadata()
        // Radicaux déjà pris dans ce lot, en minuscules : deux éléments de même nom (les compteurs
        // IMG_1234 se recoupent) ne peuvent pas partager un dossier, et une photo ne doit pas se
        // retrouver à côté d'une vidéo de même radical, que l'import prendrait pour une Live Photo.
        var used = Set<String>()
        var carried = job.deferred
        var deferred: [String] = []
        var bytes: Int64 = 0
        var error: String?
        var exhausted = false

        // Le plafond de taille est vérifié avant chaque élément : un élément plus gros que le plafond
        // passe quand même, seul ou en fin de lot.
        while job.processed < job.total, metadata.items.count < job.maxItems, bytes < job.maxBytes {
            if freeSpace() < Self.freeSpaceMargin {
                if metadata.items.isEmpty {
                    error = String(localized: "Not enough free space on the iPhone to prepare a batch (at least 500 MB is needed).")
                }
                break
            }
            guard let asset = nextAsset(&job, carried: &carried) else {
                exhausted = true
                break
            }
            let id = asset.localIdentifier
            let isVideo = asset.mediaType == .video
            let resources = PHAssetResource.assetResources(for: asset)
            // La ressource d'origine, pas la version retouchée.
            guard let main = resources.first(where: { $0.type == (isVideo ? .video : .photo) }) else {
                lines.append("failed\t\(id)\t?\tpas de fichier d'origine")
                log("ÉCHEC export \(id) : pas de fichier d'origine")
                job.failed += 1
                continue
            }
            let mainName = Self.safeName(main.originalFilename)
            let stem = (mainName as NSString).deletingPathExtension
            if used.contains(stem.lowercased()) {
                deferred.append(id)
                continue
            }

            var parts: [(PHAssetResource, String)] = [(main, mainName)]
            if !isVideo, let paired = resources.first(where: { $0.type == .pairedVideo }) {
                // La vidéo d'une Live Photo doit porter le radical de l'image pour être réappariée à l'import.
                let ext = (paired.originalFilename as NSString).pathExtension
                parts.append((paired, stem + "." + (ext.isEmpty ? "MOV" : ext)))
            }

            var written: [(name: String, size: Int64)] = []
            var failure: String?
            for (resource, fileName) in parts {
                let url = dir.appendingPathComponent(fileName)
                do {
                    try await write(resource, to: url)
                    if let date = asset.creationDate {
                        try? fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
                    }
                    let size = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
                    written.append((fileName, size))
                } catch {
                    failure = error.localizedDescription
                    try? fm.removeItem(at: url)
                    break
                }
            }
            if let failure {
                // Un élément illisible n'arrête pas l'export : il est noté et on passe au suivant.
                for file in written { try? fm.removeItem(at: dir.appendingPathComponent(file.name)) }
                let reason = failure.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
                lines.append("failed\t\(id)\t\(mainName)\t\(reason)")
                log("ÉCHEC export \(mainName) : \(reason)")
                job.failed += 1
                continue
            }

            used.insert(stem.lowercased())
            let epoch = Int(asset.creationDate?.timeIntervalSince1970 ?? 0)
            for file in written {
                lines.append("file\t\(file.name)\t\(file.size)\t\(epoch)")
                bytes += file.size
            }
            lines.append("asset\t\(id)")
            let albumPaths = userAlbumPaths(of: asset)
            metadata.items.append(LotMetadata.Item(
                id: id,
                type: isVideo ? "video" : (parts.count == 2 ? "live" : "photo"),
                files: written.map(\.name),
                date: asset.creationDate?.timeIntervalSince1970,
                favorite: asset.isFavorite,
                hidden: asset.isHidden,
                edited: resources.contains { $0.type == .adjustmentData },
                albums: albumPaths.map { $0.last ?? "" }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } },
                albumPaths: albumPaths
            ))
            job.exported += 1
            if job.exported % 5 == 0 { await progress(job.shownDone, job.shownTotal) }
        }
        // Les éléments écartés pour cause de nom déjà pris passent en tête du lot suivant.
        job.deferred = deferred + carried
        if exhausted, job.deferred.isEmpty { job.total = job.processed }
        await progress(job.shownDone, job.shownTotal)

        if metadata.items.isEmpty {
            try? fm.removeItem(at: dir)
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let url = dir.appendingPathComponent(LotMetadata.fileName)
            if let data = try? encoder.encode(metadata), (try? data.write(to: url, options: .atomic)) != nil {
                lines.append("file\t\(LotMetadata.fileName)\t\(data.count)\t\(Int(Date().timeIntervalSince1970))")
            }
        }

        let end = job.processed >= job.total || error != nil
        writeReady(name: name, job: job, end: end, lines: lines, error: error)
        log("Export, lot \(name) : \(metadata.items.count) éléments, \(bytes / 1_048_576) Mo\(end ? ", dernier lot" : "")\(error.map { " — " + $0 } ?? "")")
        job.pending = name
        job.pendingCount = metadata.items.count
        job.pendingSince = Date()
        job.finished = end
        job.number += 1
        exportJob = job
    }

    /// Le fichier `.ready` part en dernier : c'est lui qui signale au Mac que le lot est complet.
    private func writeReady(name: String, job: ExportJob, end: Bool, lines: [String], error: String?) {
        var all = ["#id\t\(job.runId)", "#end\t\(end ? 1 : 0)", "#library\t\(job.library)", "#before\t\(job.before)"]
        if let error { all.append("#error\t\(error)") }
        all += lines
        let text = all.joined(separator: "\n") + "\n"
        try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        try? text.data(using: .utf8)?.write(to: outDir.appendingPathComponent(name + ".ready"), options: .atomic)
    }
}
