import Foundation
import Network
import SwiftUI

/// Serveur de fichiers de l'app iPhone, pour le transfert par Wi-Fi.
///
/// Il n'offre que des opérations de fichiers confinées au dossier `Documents` de l'app, sur une
/// connexion chiffrée par le code d'appairage affiché à l'écran. Le code est conservé d'un lancement à l'autre
/// (sinon un transfert interrompu ne pourrait pas reprendre seul) ; l'utilisateur peut en tirer un nouveau.
@MainActor
final class NetServer: ObservableObject {
    @Published var code = ""
    @Published var message = String(localized: "Wi-Fi: starting…")
    @Published var available = false
    /// Dernier échange réussi avec un Mac.
    @Published var lastExchange: Date?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "photorestore.reseau")
    private let files = NetFiles()

    func start() {
        guard listener == nil else { return }
        // `-PRFixedCode XXXX-XXXX` au lancement impose le code : sert aux essais automatisés.
        let fixed = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["PRFixedCode"] as? String
        let chosen = fixed.map(NetTransport.normalize).flatMap { $0.count == 8 ? $0 : nil }
        if let chosen {
            code = String(chosen.prefix(4)) + "-" + String(chosen.suffix(4))
        } else if let saved = UserDefaults.standard.string(forKey: Self.codeKey), NetTransport.normalize(saved).count == 8 {
            code = saved
        } else {
            code = NetTransport.newCode()
            UserDefaults.standard.set(code, forKey: Self.codeKey)
        }

        let key = NetTransport.key(for: code)
        do {
            let listener = try NWListener(using: NetTransport.parameters(key: key))
            listener.service = NWListener.Service(type: NetTransport.serviceType)
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in self?.listenerChanged(state) }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                let channel = NetChannel(connection, queue: self.queue)
                Task.detached { await self.serve(channel) }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            available = false
            message = String(localized: "Wi-Fi unavailable: \(error.localizedDescription)")
        }
    }

    private static let codeKey = "codeAppairage"

    /// Tire un nouveau code et relance le service : tout Mac qui connaissait l'ancien est refusé.
    func renewCode() {
        UserDefaults.standard.set(NetTransport.newCode(), forKey: Self.codeKey)
        listener?.cancel()
        listener = nil
        available = false
        lastExchange = nil
        start()
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            available = true
            message = String(localized: "Wi-Fi: ready")
        case .waiting(let error), .failed(let error):
            available = false
            if case .dns = error {
                message = String(localized: "Wi-Fi: local network access denied. Allow it in Settings > Privacy & Security > Local Network.")
            } else {
                message = String(localized: "Wi-Fi unavailable: \(error.localizedDescription)")
            }
            if case .failed = state {
                listener?.cancel()
                listener = nil
            }
        default:
            break
        }
    }

    /// Traite les demandes d'un Mac jusqu'à ce qu'il ferme la connexion.
    nonisolated private func serve(_ channel: NetChannel) async {
        defer { channel.cancel() }
        do {
            try await channel.start(timeout: 15)
            while true {
                let request = try await channel.receiveHeader()
                try await files.handle(request, on: channel)
                MacPresence.touch()
                await MainActor.run { self.lastExchange = Date() }
            }
        } catch {
            // Connexion fermée, ou poignée de main refusée (mauvais code) : rien à faire.
        }
    }
}

/// Opérations de fichiers du serveur, confinées à `Documents`.
struct NetFiles: Sendable {
    let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    /// Traduit un chemin reçu en URL sous `Documents`, ou refuse.
    func resolve(_ path: String?) throws -> URL {
        guard let path else { throw NetError.remote("chemin manquant") }
        var components = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard components.first == "Documents" else { throw NetError.remote("chemin hors du dossier de l'app") }
        components.removeFirst()
        var url = root
        for component in components {
            guard !component.isEmpty, component != ".", component != "..", !component.contains("\0") else {
                throw NetError.remote("chemin refusé")
            }
            url.appendPathComponent(component)
        }
        // Aucun lien symbolique ne doit faire sortir de Documents : ni sur le chemin, ni au bout.
        let base = root.resolvingSymlinksInPath().path
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard components.isEmpty || parent == base || parent.hasPrefix(base + "/") else {
            throw NetError.remote("chemin refusé")
        }
        if let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType,
           type == .typeSymbolicLink {
            throw NetError.remote("chemin refusé")
        }
        return url
    }

    func handle(_ request: NetHeader, on channel: NetChannel) async throws {
        let manager = FileManager.default
        let url: URL
        do {
            url = try resolve(request.path)
        } catch {
            // Le contenu annoncé n'est pas lu : la connexion ne peut plus servir.
            try await channel.send(header: NetHeader(ok: false, error: "\(error)"))
            if (request.size ?? 0) > 0 { throw NetError.closed }
            return
        }

        switch request.op {
        case "stat":
            var isDirectory: ObjCBool = false
            let exists = manager.fileExists(atPath: url.path, isDirectory: &isDirectory)
            let size = exists && !isDirectory.boolValue
                ? ((try? manager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0) : 0
            try await channel.send(header: NetHeader(size: size, ok: true, exists: exists, isDir: isDirectory.boolValue))

        case "mkdir":
            do {
                try manager.createDirectory(at: url, withIntermediateDirectories: true)
                try await channel.send(header: NetHeader(ok: true))
            } catch {
                try await channel.send(header: NetHeader(ok: false, error: error.localizedDescription))
            }

        case "list":
            var entries: [NetEntry] = []
            let prefix = url.resolvingSymlinksInPath().path + "/"
            if let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) {
                for case let item as URL in enumerator {
                    guard let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                          values.isRegularFile == true else { continue }
                    let path = item.resolvingSymlinksInPath().path
                    guard path.hasPrefix(prefix) else { continue }
                    entries.append(NetEntry(p: String(path.dropFirst(prefix.count)), s: Int64(values.fileSize ?? 0)))
                }
            }
            let body = try JSONEncoder().encode(entries)
            try await channel.send(header: NetHeader(size: Int64(body.count), ok: true))
            try await channel.send(body)

        case "get":
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let handle = try? FileHandle(forReadingFrom: url) else {
                try await channel.send(header: NetHeader(ok: false, error: "fichier introuvable"))
                return
            }
            defer { try? handle.close() }
            let size = Int64(values.fileSize ?? 0)
            try await channel.send(header: NetHeader(size: size, ok: true))
            try await channel.send(file: handle, size: size)

        case "put":
            let size = request.size ?? 0
            let free = (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                .volumeAvailableCapacityForImportantUsage ?? Int64.max
            // Fichier temporaire à côté de la cible, renommé une fois complet : l'app ne voit jamais
            // un fichier à moitié écrit (le manifeste `.ready` en particulier).
            let temporary = url.deletingLastPathComponent()
                .appendingPathComponent(".\(url.lastPathComponent).partiel-\(UUID().uuidString)")
            var failure: String?
            var handle: FileHandle?
            if size + 200 * 1024 * 1024 > free {
                failure = "plus assez de place sur l'iPhone"
            } else {
                do {
                    try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    guard manager.createFile(atPath: temporary.path, contents: nil) else {
                        throw NetError.local("création impossible")
                    }
                    handle = try FileHandle(forWritingTo: temporary)
                } catch {
                    failure = "écriture impossible : \(error.localizedDescription)"
                }
            }
            guard let handle else {
                try await channel.send(header: NetHeader(ok: false, error: failure))
                if size > 0 { throw NetError.closed }
                return
            }
            do {
                try await channel.receive(into: handle, size: size)
                try handle.close()
                if let mtime = request.mtime {
                    try? manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: mtime)], ofItemAtPath: temporary.path)
                }
                if manager.fileExists(atPath: url.path) { try manager.removeItem(at: url) }
                try manager.moveItem(at: temporary, to: url)
            } catch {
                try? handle.close()
                try? manager.removeItem(at: temporary)
                throw error
            }
            try await channel.send(header: NetHeader(ok: true))

        default:
            try await channel.send(header: NetHeader(ok: false, error: "opération inconnue"))
            if (request.size ?? 0) > 0 { throw NetError.closed }
        }
    }
}
