import CommonCrypto
import Foundation
import Network

/// Transport par réseau local, commun à l'app iPhone (serveur) et à l'app Mac (client).
///
/// Le réseau ne fait que remplacer `devicectl device copy to/from` : il transporte des fichiers
/// vers et depuis le dossier `Documents` de l'app iPhone. Le protocole d'échange (inbox, done,
/// export…) reste celui des scripts.
///
/// Format : sur une connexion TLS, une suite de messages. Chaque message est un en-tête
/// (4 octets de longueur, gros-boutiste, puis du JSON) suivi de `size` octets de contenu quand
/// l'opération en porte (`put`, réponse à `get` et à `list`).
enum NetTransport {
    /// Type de service Bonjour annoncé par l'app iPhone.
    static let serviceType = "_photorestore._tcp"

    /// Taille des morceaux lus et écrits : rien de plus gros n'est gardé en mémoire.
    static let chunk = 1 << 20

    /// Alphabet des codes d'appairage : sans I, O, 0 ni 1, trop faciles à confondre.
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    /// Longueur d'un code d'appairage : 12 caractères d'un alphabet de 32, soit 60 bits. Quelqu'un
    /// qui se fait passer pour l'iPhone sur le réseau obtient de quoi essayer des codes hors ligne ;
    /// à 60 bits et 200 000 itérations par essai, c'est hors de portée.
    static let codeLength = 12

    /// Nouveau code d'appairage, affiché « XXXX-XXXX-XXXX ».
    static func newCode() -> String {
        var generator = SystemRandomNumberGenerator()
        return display(String((0..<codeLength).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &generator)] }))
    }

    /// Ramène un code saisi à sa forme de référence : majuscules, sans tiret ni espace.
    static func normalize(_ code: String) -> String {
        String(code.uppercased().filter { alphabet.contains($0) })
    }

    /// Forme affichée d'un code, complet ou en cours de saisie : groupes de 4 séparés par un tiret.
    static func display(_ code: String) -> String {
        let clean = Array(normalize(code).prefix(codeLength))
        return stride(from: 0, to: clean.count, by: 4).map { String(clean[$0..<min($0 + 4, clean.count)]) }.joined(separator: "-")
    }

    static func isComplete(_ code: String) -> Bool { normalize(code).count == codeLength }

    /// Clé partagée dérivée du code (PBKDF2-HMAC-SHA256). Le nombre d'itérations rend coûteux
    /// l'essai de codes par quelqu'un qui aurait obtenu une poignée de main.
    static func key(for code: String) -> Data {
        let password = Array(normalize(code).utf8)
        let salt = Array("PhotoRestore appairage v2".utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        _ = password.withUnsafeBufferPointer { passwordBytes in
            passwordBytes.withMemoryRebound(to: CChar.self) { chars in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), chars.baseAddress, chars.count,
                                     salt, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000,
                                     &derived, derived.count)
            }
        }
        return Data(derived)
    }

    /// Suite de chiffrement exigée : TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256. L'échange de clés
    /// éphémères fait qu'une connexion enregistrée ne peut pas être déchiffrée plus tard, même par
    /// quelqu'un qui finirait par connaître le code.
    static let suite: UInt16 = 0xCCAC

    /// Paramètres d'une connexion chiffrée TLS 1.2 à clé prépartagée : sans la bonne clé, la
    /// poignée de main échoue et aucune opération n'est possible. La pile réseau propose d'elle-même
    /// d'autres suites à clé prépartagée : `NetChannel.start` refuse toute connexion qui n'a pas
    /// négocié `suite`.
    static func parameters(key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let keyData = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("PhotoRestore".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions,
                                                keyData as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(
            tls.securityProtocolOptions,
            tls_ciphersuite_t(rawValue: suite)!)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.noDelay = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = false
        return parameters
    }
}

/// En-tête d'un message, demande ou réponse.
struct NetHeader: Codable {
    /// Demande : `stat`, `list`, `get`, `put`, `mkdir`. Absent dans une réponse.
    var op: String?
    /// Chemin relatif à l'app, qui commence par `Documents`.
    var path: String?
    /// Nombre d'octets de contenu qui suivent l'en-tête.
    var size: Int64?
    /// Date de modification à donner au fichier écrit (`put`).
    var mtime: Double?
    // Réponse
    var ok: Bool?
    var error: String?
    var exists: Bool?
    var isDir: Bool?
}

/// Une entrée de la réponse à `list` : chemin relatif au dossier demandé, et taille.
struct NetEntry: Codable {
    var p: String
    var s: Int64
}

enum NetError: Error, CustomStringConvertible {
    case closed
    case timeout
    /// La poignée de main TLS a échoué : en pratique, le code d'appairage est faux.
    case handshake(String)
    case connection(String)
    case remote(String)
    case local(String)

    var description: String {
        switch self {
        case .closed: return String(localized: "connection closed by the other device")
        case .timeout: return String(localized: "no response")
        case .handshake(let detail): return String(localized: "connection refused (\(detail))")
        case .connection(let detail): return detail
        case .remote(let detail): return detail
        case .local(let detail): return detail
        }
    }
}

/// Enveloppe d'une `NWConnection` : attente de la connexion, lecture et écriture exactes.
final class NetChannel: @unchecked Sendable {
    let connection: NWConnection
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var startContinuation: CheckedContinuation<Void, Error>?

    init(_ connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    /// Démarre la connexion et attend qu'elle soit prête (poignée de main TLS comprise).
    func start(timeout: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock()
            startContinuation = continuation
            lock.unlock()
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard let self else { return }
                    if self.negotiatedSuite() == NetTransport.suite {
                        self.finishStart(nil)
                    } else {
                        // Un pair qui ne sait faire que l'ancienne suite : on ne parle pas avec lui.
                        self.finishStart(NetError.handshake(String(localized: "outdated version on the other device")))
                        self.connection.cancel()
                    }
                case .failed(let error), .waiting(let error):
                    self?.finishStart(Self.translate(error))
                    self?.connection.cancel()
                case .cancelled:
                    self?.finishStart(NetError.closed)
                default:
                    break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self else { return }
                if self.finishStart(NetError.timeout) { self.connection.cancel() }
            }
            connection.start(queue: queue)
        }
    }

    private func negotiatedSuite() -> UInt16 {
        guard let metadata = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else { return 0 }
        return sec_protocol_metadata_get_negotiated_tls_ciphersuite(metadata.securityProtocolMetadata).rawValue
    }

    @discardableResult
    private func finishStart(_ error: Error?) -> Bool {
        lock.lock()
        let continuation = startContinuation
        startContinuation = nil
        lock.unlock()
        guard let continuation else { return false }
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
        return true
    }

    static func translate(_ error: NWError) -> NetError {
        switch error {
        case .tls(let status):
            return .handshake("TLS \(status)")
        case .posix(let code) where code == .ECONNRESET || code == .EPIPE:
            return .closed
        default:
            return .connection(error.localizedDescription)
        }
    }

    func cancel() { connection.cancel() }

    /// Lit entre 1 et `max` octets.
    func receiveChunk(max: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: max) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: Self.translate(error))
                } else if isComplete {
                    continuation.resume(throwing: NetError.closed)
                } else {
                    continuation.resume(throwing: NetError.closed)
                }
            }
        }
    }

    /// Lit exactement `count` octets (pour les en-têtes : jamais pour le contenu d'un fichier).
    func receive(exactly count: Int) async throws -> Data {
        guard count > 0 else { return Data() }
        return try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let data, data.count == count {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: Self.translate(error))
                } else {
                    continuation.resume(throwing: NetError.closed)
                }
            }
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: Self.translate(error))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func send(header: NetHeader) async throws {
        let body = try JSONEncoder().encode(header)
        var length = UInt32(body.count).bigEndian
        var message = Data(bytes: &length, count: 4)
        message.append(body)
        try await send(message)
    }

    func receiveHeader() async throws -> NetHeader {
        let prefix = try await receive(exactly: 4)
        let length = prefix.reduce(0) { ($0 << 8) | Int($1) }
        guard length > 0, length <= 1 << 16 else { throw NetError.remote("en-tête illisible") }
        return try JSONDecoder().decode(NetHeader.self, from: try await receive(exactly: length))
    }

    /// Envoie le contenu d'un fichier ouvert, morceau par morceau.
    func send(file handle: FileHandle, size: Int64, sent: ((Int) -> Void)? = nil) async throws {
        var remaining = size
        while remaining > 0 {
            let wanted = Int(min(Int64(NetTransport.chunk), remaining))
            guard let data = try handle.read(upToCount: wanted), !data.isEmpty else {
                throw NetError.local("fichier plus court que prévu")
            }
            try await send(data)
            sent?(data.count)
            remaining -= Int64(data.count)
        }
    }

    /// Reçoit `size` octets et les écrit dans un fichier ouvert, morceau par morceau.
    func receive(into handle: FileHandle, size: Int64) async throws {
        var remaining = size
        while remaining > 0 {
            let data = try await receiveChunk(max: Int(min(Int64(NetTransport.chunk), remaining)))
            try handle.write(contentsOf: data)
            remaining -= Int64(data.count)
        }
    }
}
