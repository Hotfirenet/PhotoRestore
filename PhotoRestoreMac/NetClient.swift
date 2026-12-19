import Foundation
import Network

/// Client du serveur de fichiers de l'app iPhone (transfert par Wi-Fi).
///
/// Sert à l'app Mac pour vérifier le code, et à l'outil de copie que les scripts appellent à la
/// place de `devicectl` (voir `CopyTool`).
final class NetClient {
    private let channel: NetChannel
    private static let queue = DispatchQueue(label: "photorestore.reseau.client")

    private init(channel: NetChannel) { self.channel = channel }

    /// Ouvre une connexion vers l'iPhone qui annonce ce nom de service Bonjour.
    static func connect(peer: String, code: String, timeout: TimeInterval = 10) async throws -> NetClient {
        let endpoint = NWEndpoint.service(name: peer, type: NetTransport.serviceType, domain: "local.", interface: nil)
        let connection = NWConnection(to: endpoint, using: NetTransport.parameters(key: NetTransport.key(for: code)))
        let channel = NetChannel(connection, queue: queue)
        try await channel.start(timeout: timeout)
        return NetClient(channel: channel)
    }

    /// Cherche les iPhone qui ont PhotoRestore ouverte, pendant `duration` secondes au plus.
    static func discover(duration: TimeInterval, stopAtFirst: Bool) async -> [String] {
        await withCheckedContinuation { continuation in
            let browser = NWBrowser(for: .bonjour(type: NetTransport.serviceType, domain: nil), using: NWParameters())
            var names: [String] = []
            var done = false
            let finish = {
                guard !done else { return }
                done = true
                browser.cancel()
                continuation.resume(returning: names)
            }
            browser.browseResultsChangedHandler = { results, _ in
                names = results.compactMap { result -> String? in
                    if case .service(let name, _, _, _) = result.endpoint { return name }
                    return nil
                }.sorted()
                if stopAtFirst, !names.isEmpty { finish() }
            }
            browser.stateUpdateHandler = { state in
                if case .failed = state { finish() }
            }
            browser.start(queue: queue)
            queue.asyncAfter(deadline: .now() + duration) { finish() }
        }
    }

    enum CheckResult { case ok, badCode, unreachable(String) }

    /// Vérifie qu'on atteint l'iPhone avec ce code.
    static func check(peer: String, code: String) async -> CheckResult {
        do {
            let client = try await connect(peer: peer, code: code)
            defer { client.close() }
            _ = try await client.stat("Documents")
            return .ok
        } catch NetError.handshake, NetError.closed {
            return .badCode
        } catch NetError.timeout {
            // Avec un mauvais code, la poignée de main ne se termine jamais : si l'iPhone est
            // visible sur le réseau, c'est le code qui est en cause.
            let visible = await discover(duration: 3, stopAtFirst: false).contains(peer)
            return visible ? .badCode : .unreachable(String(localized: "no response"))
        } catch {
            return .unreachable("\(error)")
        }
    }

    func close() { channel.cancel() }

    private func reply() async throws -> NetHeader {
        let header = try await channel.receiveHeader()
        guard header.ok == true else { throw NetError.remote(header.error ?? "refus de l'iPhone") }
        return header
    }

    /// Existence et nature d'un chemin de l'iPhone.
    func stat(_ path: String) async throws -> (exists: Bool, isDirectory: Bool) {
        try await channel.send(header: NetHeader(op: "stat", path: path))
        let header = try await reply()
        return (header.exists ?? false, header.isDir ?? false)
    }

    func makeDirectory(_ path: String) async throws {
        try await channel.send(header: NetHeader(op: "mkdir", path: path))
        _ = try await reply()
    }

    func list(_ path: String) async throws -> [NetEntry] {
        try await channel.send(header: NetHeader(op: "list", path: path))
        let header = try await reply()
        let size = Int(header.size ?? 0)
        guard size <= 64 << 20 else { throw NetError.remote("liste trop longue") }
        return try JSONDecoder().decode([NetEntry].self, from: try await channel.receive(exactly: size))
    }

    /// Envoie un fichier du Mac vers l'iPhone.
    func put(_ source: URL, to path: String) async throws {
        let values = try source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = Int64(values.fileSize ?? 0)
        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }
        try await channel.send(header: NetHeader(op: "put", path: path, size: size,
                                                 mtime: values.contentModificationDate?.timeIntervalSince1970))
        try await channel.send(file: handle, size: size)
        _ = try await reply()
    }

    /// Récupère un fichier de l'iPhone. Il n'apparaît à sa place qu'une fois complet.
    func get(_ path: String, to destination: URL) async throws {
        try await channel.send(header: NetHeader(op: "get", path: path))
        let header = try await reply()
        let manager = FileManager.default
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).partiel-\(UUID().uuidString)")
        // La taille est annoncée par l'iPhone : elle ne doit pas pouvoir remplir le disque du Mac.
        let size = header.size ?? 0
        let free = (try? destination.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? Int64.max
        guard size >= 0, size <= free - 500 * 1024 * 1024 else {
            throw NetError.local(String(localized: "not enough free space on the Mac"))
        }
        guard manager.createFile(atPath: temporary.path, contents: nil) else {
            throw NetError.local("écriture impossible : \(temporary.path)")
        }
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            try await channel.receive(into: handle, size: size)
            try handle.close()
            if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
            try manager.moveItem(at: temporary, to: destination)
        } catch {
            try? handle.close()
            try? manager.removeItem(at: temporary)
            throw error
        }
    }
}

/// Mode ligne de commande de l'app Mac : `PhotoRestoreMac --copy to|from|check …`.
///
/// C'est l'équivalent réseau de `xcrun devicectl device copy` pour `restore.sh` et `export.sh` :
///
///     --copy to   --source <fichier ou dossier du Mac> --destination Documents/…
///     --copy from --source Documents/…                 --destination <chemin sur le Mac>
///     --copy check                                     vérifie l'iPhone et le code
///     --copy list                                      affiche les iPhone trouvés sur le réseau
///
/// L'iPhone et le code viennent de l'environnement, pour ne pas apparaître dans la liste des
/// processus : `PHOTORESTORE_PEER` (nom affiché par l'app Mac ; facultatif s'il n'y a qu'un
/// iPhone) et `PHOTORESTORE_CODE`.
///
/// Codes de sortie : 0 réussi, 1 échec, 2 mauvais arguments, 3 code refusé, 4 iPhone introuvable.
enum CopyTool {
    static func run(arguments: [String]) -> Never {
        Task.detached {
            let code = await perform(arguments)
            exit(code)
        }
        dispatchMain()
    }

    private static func fail(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    /// Message de l'outil dans la langue du script qui l'appelle (`PHOTORESTORE_LANG`, fr ou en),
    /// pour que tout ce que le script affiche soit dans la même langue ; sinon celle du système.
    private static func tr(_ value: String.LocalizationValue) -> String {
        if let language = ProcessInfo.processInfo.environment["PHOTORESTORE_LANG"],
           let path = Bundle.main.path(forResource: language, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return String(localized: value, bundle: bundle)
        }
        return String(localized: value)
    }

    private static func perform(_ arguments: [String]) async -> Int32 {
        guard let index = arguments.firstIndex(of: "--copy"), index + 1 < arguments.count else { return 2 }
        let action = arguments[index + 1]
        var source: String?
        var destination: String?
        var i = index + 2
        while i < arguments.count {
            if arguments[i] == "--source", i + 1 < arguments.count { source = arguments[i + 1]; i += 2 }
            else if arguments[i] == "--destination", i + 1 < arguments.count { destination = arguments[i + 1]; i += 2 }
            else { i += 1 }
        }

        if action == "list" {
            for name in await NetClient.discover(duration: 3, stopAtFirst: false) { print(name) }
            return 0
        }

        let environment = ProcessInfo.processInfo.environment
        guard let code = environment["PHOTORESTORE_CODE"], NetTransport.isComplete(code) else {
            fail(tr("Code missing or incomplete: put in PHOTORESTORE_CODE the 12-character code shown by PhotoRestore on the iPhone."))
            return 3
        }
        var peer = environment["PHOTORESTORE_PEER"] ?? ""
        if peer.isEmpty {
            let found = await NetClient.discover(duration: 5, stopAtFirst: true)
            guard found.count == 1 else {
                let names = found.joined(separator: ", ")
                fail(found.isEmpty
                     ? tr("No iPhone found on the network: open PhotoRestore on the iPhone, on the same Wi-Fi as the Mac, and allow local network access on both sides.")
                     : tr("Several iPhones found (\(names)): choose one with PHOTORESTORE_PEER."))
                return 4
            }
            peer = found[0]
        }

        let client: NetClient
        do {
            client = try await NetClient.connect(peer: peer, code: code)
        } catch NetError.handshake {
            fail(tr("Code refused by the iPhone: check the code shown by PhotoRestore."))
            return 3
        } catch NetError.closed {
            fail(tr("Code refused by the iPhone: check the code shown by PhotoRestore."))
            return 3
        } catch NetError.timeout {
            // Avec un mauvais code, la poignée de main ne se termine jamais. Si l'iPhone est bien
            // visible sur le réseau, c'est donc le code qui est en cause.
            if await NetClient.discover(duration: 3, stopAtFirst: false).contains(peer) {
                fail(tr("Code refused by the iPhone: check the code shown by PhotoRestore."))
                return 3
            }
            fail(tr("iPhone “\(peer)” not found on the network: PhotoRestore must be open in the foreground, on the same Wi-Fi as the Mac."))
            return 4
        } catch {
            let detail = String(describing: error)
            fail(tr("Cannot reach iPhone “\(peer)” over the network (\(detail)): PhotoRestore must be open in the foreground, on the same Wi-Fi as the Mac."))
            return 4
        }
        defer { client.close() }

        do {
            switch action {
            case "check":
                _ = try await client.stat("Documents")
                return 0

            case "to":
                guard let source, let destination else { return 2 }
                let url = URL(fileURLWithPath: source)
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                    fail(tr("Not found: \(source)"))
                    return 1
                }
                guard isDirectory.boolValue else {
                    try await client.put(url, to: destination)
                    return 0
                }
                try await client.makeDirectory(destination)
                let base = url.resolvingSymlinksInPath().path + "/"
                guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else { return 1 }
                // La liste est petite (des noms) ; les contenus, eux, passent au fil de l'eau.
                var files: [URL] = []
                for case let item as URL in enumerator where (try? item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    files.append(item)
                }
                for file in files {
                    let path = file.resolvingSymlinksInPath().path
                    guard path.hasPrefix(base) else { continue }
                    try await client.put(file, to: destination + "/" + path.dropFirst(base.count))
                }
                return 0

            case "from":
                guard let source, let destination else { return 2 }
                let state = try await client.stat(source)
                guard state.exists else { return 1 }
                let target = URL(fileURLWithPath: destination)
                guard state.isDirectory else {
                    try await client.get(source, to: target)
                    return 0
                }
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                for entry in try await client.list(source) {
                    let parts = entry.p.split(separator: "/").map(String.init)
                    guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else { continue }
                    try await client.get(source + "/" + entry.p, to: parts.reduce(target) { $0.appendingPathComponent($1) })
                }
                return 0

            default:
                return 2
            }
        } catch {
            let detail = String(describing: error)
            fail(tr("Transfer failed: \(detail)"))
            return 1
        }
    }
}
