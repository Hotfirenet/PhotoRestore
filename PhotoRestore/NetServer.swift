import Foundation
import Network
import Security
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
    nonisolated private let slots = ConnectionSlots(limit: 8)

    func start() {
        guard listener == nil else { return }
        var chosen: String?
        #if DEBUG
        // `-PRFixedCode XXXX-XXXX-XXXX` au lancement impose le code : sert aux essais automatisés,
        // et n'existe que dans les versions de développement.
        if let fixed = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["PRFixedCode"] as? String,
           NetTransport.isComplete(fixed) {
            chosen = NetTransport.display(fixed)
        }
        #endif
        // Les versions précédentes rangeaient le code dans les réglages de l'app : on n'en garde rien.
        UserDefaults.standard.removeObject(forKey: "codeAppairage")
        if let chosen {
            code = chosen
        } else if let saved = CodeStore.read(), NetTransport.isComplete(saved) {
            code = NetTransport.display(saved)
        } else {
            code = NetTransport.newCode()
            CodeStore.write(code)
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
                // Quelques connexions à la fois suffisent à un Mac : au-delà, on refuse, pour qu'un
                // appareil du réseau ne puisse pas en ouvrir sans fin avant même d'avoir donné le code.
                guard self.slots.take() else { connection.cancel(); return }
                let channel = NetChannel(connection, queue: self.queue)
                Task.detached {
                    await self.serve(channel)
                    self.slots.give()
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            available = false
            message = String(localized: "Wi-Fi unavailable: \(error.localizedDescription)")
        }
    }

    /// Tire un nouveau code et relance le service : tout Mac qui connaissait l'ancien est refusé.
    func renewCode() {
        CodeStore.write(NetTransport.newCode())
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

/// Compte les connexions ouvertes en même temps.
final class ConnectionSlots: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var used = 0
    init(limit: Int) { self.limit = limit }
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard used < limit else { return false }
        used += 1
        return true
    }
    func give() {
        lock.lock(); defer { lock.unlock() }
        used = max(0, used - 1)
    }
}

/// Rangement du code d'appairage dans le trousseau : il ne quitte pas cet iPhone (ni sauvegarde,
/// ni synchronisation) et n'est lisible qu'appareil déverrouillé.
enum CodeStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "PhotoRestore",
        kSecAttrAccount as String: "code d'appairage",
    ]

    static func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ code: String) {
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(code.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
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
            try await channel.send(file: handle, size: size) { MacPresence.served($0) }

        case "put":
            let size = request.size ?? 0
            // Jamais sur un dossier (le remplacement le supprimerait avec son contenu), ni sur la racine.
            var targetIsDirectory: ObjCBool = false
            if url.path == root.path || (manager.fileExists(atPath: url.path, isDirectory: &targetIsDirectory) && targetIsDirectory.boolValue) {
                try await channel.send(header: NetHeader(ok: false, error: "la cible est un dossier"))
                if size > 0 { throw NetError.closed }
                return
            }
            let free = (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                .volumeAvailableCapacityForImportantUsage ?? Int64.max
            // Fichier temporaire à côté de la cible, renommé une fois complet : l'app ne voit jamais
            // un fichier à moitié écrit (le manifeste `.ready` en particulier).
            let temporary = url.deletingLastPathComponent()
                .appendingPathComponent(".\(url.lastPathComponent).partiel-\(UUID().uuidString)")
            var failure: String?
            var handle: FileHandle?
            if size < 0 || size > free - 200 * 1024 * 1024 {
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
                if manager.fileExists(atPath: url.path) {
                    _ = try manager.replaceItemAt(url, withItemAt: temporary)
                } else {
                    try manager.moveItem(at: temporary, to: url)
                }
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
