import AVFoundation
import Foundation
import ImageIO
import Photos
import UIKit

/// Résultat d'un lot, écrit dans Documents/done/<lot>.json pour que le Mac sache que c'est fini.
struct BatchResult: Codable {
    var batch: String
    /// Identifiant de l'envoi, recopié depuis le manifeste : le script s'en sert pour ne pas
    /// confondre ce résultat avec celui d'un ancien lot du même nom.
    var runId: String?
    var total = 0
    var photos = 0
    var livePhotos = 0
    var videos = 0
    var skipped = 0
    /// Éléments déjà présents dans la photothèque, sautés au lieu d'être importés une seconde fois.
    var duplicates = 0
    var brokenLivePairs: [String] = []
    var failed: [String] = []
}

extension BatchResult {
    /// Décodage tolérant : les résultats écrits avant la détection des doublons n'ont pas de champ `duplicates`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        batch = try c.decode(String.self, forKey: .batch)
        runId = try c.decodeIfPresent(String.self, forKey: .runId)
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        photos = try c.decodeIfPresent(Int.self, forKey: .photos) ?? 0
        livePhotos = try c.decodeIfPresent(Int.self, forKey: .livePhotos) ?? 0
        videos = try c.decodeIfPresent(Int.self, forKey: .videos) ?? 0
        skipped = try c.decodeIfPresent(Int.self, forKey: .skipped) ?? 0
        duplicates = try c.decodeIfPresent(Int.self, forKey: .duplicates) ?? 0
        brokenLivePairs = try c.decodeIfPresent([String].self, forKey: .brokenLivePairs) ?? []
        failed = try c.decodeIfPresent([String].self, forKey: .failed) ?? []
    }
}

@MainActor
final class Importer: ObservableObject {
    @Published var authorized = true
    /// Vrai si l'app a l'accès complet à la photothèque et peut donc repérer les doublons.
    @Published var detection = false
    @Published var statusLine = "Démarrage…"
    @Published var currentBatch: String?
    @Published var done = 0
    @Published var total = 0
    @Published var totalImported = 0
    @Published var totalFailed = 0
    @Published var totalDuplicates = 0
    @Published var finishedBatches: [String] = []

    private var started = false

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            // L'accès complet sert uniquement à repérer les doublons. S'il est refusé ou limité,
            // on se rabat sur le droit d'ajout seul : l'import marche comme avant, sans détection.
            var status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            detection = (status == .authorized)
            if !detection {
                status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            }
            authorized = (status == .authorized)
            guard authorized else {
                statusLine = "Accès aux photos refusé. Dans Réglages > PhotoRestore > Photos, choisis « Accès complet » (ou « Ajouter des photos seulement », sans détection des doublons), puis relance l'app."
                return
            }
            await loop()
        }
    }

    private func loop() async {
        let worker = Worker()
        await worker.prepare()
        statusLine = "En attente d'un lot envoyé depuis le Mac…"
        while true {
            guard let batch = await worker.nextReadyBatch() else {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            currentBatch = batch
            done = 0
            total = 0
            // L'index est refait à chaque lot : il tient compte de ce que les lots précédents ont ajouté.
            statusLine = "Analyse de la photothèque…"
            detection = await worker.buildIndex()
            statusLine = "Import du lot \(batch)…"
            let result = await worker.process(batch: batch) { d, t in
                await MainActor.run {
                    self.done = d
                    self.total = t
                }
            }
            totalImported += result.photos + result.livePhotos + result.videos
            totalFailed += result.failed.count
            totalDuplicates += result.duplicates
            finishedBatches.append(batch)
            currentBatch = nil
            statusLine = "Lot \(batch) terminé. En attente du suivant…"
        }
    }
}

actor Worker {
    private static let imageExts: Set<String> = ["heic", "heif", "jpg", "jpeg", "png", "webp", "gif", "avif", "tif", "tiff", "dng"]
    private static let videoExts: Set<String> = ["mov", "mp4", "m4v"]

    private struct Item {
        var photo: URL?
        var video: URL?
        var paired = false
        var name: String { (photo ?? video)!.lastPathComponent }
    }

    /// Ce qu'on sait d'un fichier entrant avant de l'importer.
    private struct FileInfo {
        /// Date à imposer à l'import (manifeste), nil si le fichier porte déjà la sienne.
        var fallback: Date?
        /// Date que l'élément aura dans la photothèque, nil si on ne sait pas la prévoir.
        var expected: ExpectedDate?
        var width = 0
        var height = 0
        var duration: Double = 0
    }

    private enum ExpectedDate {
        /// Instant connu sans ambiguïté (métadonnées vidéo, ou date du manifeste imposée à l'import).
        case exact(TimeInterval)
        /// Heure locale lue dans l'EXIF, fuseau inconnu, exprimée comme si elle était en UTC.
        case wallClock(TimeInterval)
    }

    /// Un élément déjà présent dans la photothèque, réduit à ce qui sert à la comparaison.
    private struct Existing {
        var isVideo: Bool
        var date: TimeInterval
        var width: Int
        var height: Int
        var duration: Double
        /// Retouché sur l'iPhone : dimensions et durée sont celles de la version retouchée, on ne les compare pas.
        var edited: Bool
        /// Nom (en minuscules) de la vidéo d'une Live Photo.
        var pairedVideo: String?
    }

    private static let exifFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    /// Index de la photothèque par nom d'origine en minuscules. nil : détection des doublons inactive.
    private var index: [String: [Existing]]?
    /// Éléments que Photos a enregistrés sous un nom technique (identifiant) au lieu du nom du fichier.
    private var renamed: [Existing] = []
    private static let technicalName = try! NSRegularExpression(pattern: "^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\\.[a-z0-9]+$")

    private let fm = FileManager.default
    private let docs: URL
    private let inbox: URL
    private let doneDir: URL
    private let failedDir: URL
    private let logURL: URL

    init() {
        docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        inbox = docs.appendingPathComponent("inbox", isDirectory: true)
        doneDir = docs.appendingPathComponent("done", isDirectory: true)
        failedDir = docs.appendingPathComponent("failed", isDirectory: true)
        logURL = docs.appendingPathComponent("log.txt")
    }

    func prepare() {
        for dir in [inbox, doneDir, failedDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    /// Un lot est prêt quand le Mac a déposé `inbox/<lot>.ready` (envoyé après tous les fichiers).
    func nextReadyBatch() -> String? {
        let names = (try? fm.contentsOfDirectory(atPath: inbox.path)) ?? []
        return names.filter { $0.hasSuffix(".ready") }.sorted().first.map { String($0.dropLast(".ready".count)) }
    }

    func process(batch: String, progress: @Sendable (Int, Int) async -> Void) async -> BatchResult {
        let dir = inbox.appendingPathComponent(batch, isDirectory: true)
        let readyURL = inbox.appendingPathComponent(batch + ".ready")
        var result = BatchResult(batch: batch)

        // Manifeste : une ligne « #id<TAB>identifiant de l'envoi », puis « nom<TAB>date de modification (epoch) »
        // par fichier, utilisée quand le fichier n'a pas de date interne.
        var dates: [String: Date] = [:]
        if let text = try? String(contentsOf: readyURL, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t")
                if parts.count == 2, parts[0] == "#id" {
                    result.runId = String(parts[1])
                } else if parts.count == 2, let t = TimeInterval(parts[1]) {
                    dates[String(parts[0])] = Date(timeIntervalSince1970: t)
                }
            }
        }

        let (items, skipped) = buildItems(in: dir)
        result.total = items.count
        result.skipped = skipped.count
        for url in skipped { try? fm.removeItem(at: url) }
        log("Lot \(batch) : \(items.count) éléments, \(skipped.count) fichiers ignorés, détection des doublons \(index == nil ? "inactive" : "active")")

        for (index, item) in items.enumerated() {
            await importItem(item, batch: batch, dates: dates, result: &result)
            if index % 5 == 0 || index == items.count - 1 {
                await progress(index + 1, items.count)
            }
        }

        if let data = try? JSONEncoder().encode(result) {
            try? data.write(to: doneDir.appendingPathComponent(batch + ".json"), options: .atomic)
        }
        try? fm.removeItem(at: readyURL)
        try? fm.removeItem(at: dir)
        log("Lot \(batch) terminé : \(result.photos) photos, \(result.livePhotos) Live Photos, \(result.videos) vidéos, \(result.duplicates) doublons sautés, \(result.failed.count) échecs")
        return result
    }

    // MARK: - Doublons

    /// Relit la photothèque et note, pour chaque élément, son nom d'origine, sa date et ses dimensions.
    /// Renvoie false (et désactive la détection) si l'app n'a pas l'accès complet.
    /// Seules les métadonnées sont lues, aucune image n'est chargée : quelques dizaines de secondes
    /// et quelques Mo pour une dizaine de milliers d'éléments.
    func buildIndex() -> Bool {
        index = nil
        renamed = []
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return false }

        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        options.includeAssetSourceTypes = [.typeUserLibrary]
        let assets = PHAsset.fetchAssets(with: options)

        let start = Date()
        var built: [String: [Existing]] = [:]
        var technical: [Existing] = []
        assets.enumerateObjects { asset, _, _ in
            autoreleasepool {
                guard asset.mediaType == .image || asset.mediaType == .video,
                      let date = asset.creationDate else { return }
                let isVideo = asset.mediaType == .video
                let resources = PHAssetResource.assetResources(for: asset)
                // La ressource d'origine garde son nom même après une retouche.
                guard let main = resources.first(where: { $0.type == (isVideo ? .video : .photo) }) else { return }
                let entry = Existing(
                    isVideo: isVideo,
                    date: date.timeIntervalSince1970,
                    width: asset.pixelWidth,
                    height: asset.pixelHeight,
                    duration: asset.duration,
                    edited: resources.contains { $0.type == .adjustmentData },
                    pairedVideo: resources.first { $0.type == .pairedVideo }?.originalFilename.lowercased()
                )
                let name = main.originalFilename.lowercased()
                built[name, default: []].append(entry)
                if Self.technicalName.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil {
                    technical.append(entry)
                }
            }
        }
        index = built
        renamed = technical
        log("Photothèque analysée : \(assets.count) éléments en \(Int(Date().timeIntervalSince(start))) s")
        return true
    }

    /// Dit si le fichier (ou la paire Live Photo) est déjà dans la photothèque.
    ///
    /// Un faux « doublon » ferait disparaître une photo sans l'importer, alors qu'un faux « nouveau »
    /// ne crée qu'un doublon : dans le doute on importe. Il faut donc que TOUT concorde :
    /// - même type (image ou vidéo) et même nom d'origine, extension comprise, à la casse près ;
    /// - pour une paire Live Photo, l'élément existant doit être une Live Photo dont la vidéo porte
    ///   le même nom que le .mov entrant ;
    /// - même date de prise de vue (voir `sameDate`) ;
    /// - mêmes dimensions en pixels (image) ou même durée à 0,5 s près (vidéo), sauf si l'élément
    ///   existant a été retouché sur l'iPhone, car ces valeurs décrivent alors la version retouchée.
    /// Le nom seul ne suffit pas : les compteurs IMG_1234 repartent de zéro et se recoupent entre appareils.
    private func isDuplicate(_ url: URL, pairedVideo: URL? = nil, isVideo: Bool, info: FileInfo) -> Bool {
        guard let index, let expected = info.expected else { return false }
        let candidates = (index[url.lastPathComponent.lowercased()] ?? []).filter { $0.isVideo == isVideo }
        guard !candidates.isEmpty else {
            return isRenamedDuplicate(isVideo: isVideo, paired: pairedVideo != nil, expected: expected, info: info)
        }
        let paired = pairedVideo?.lastPathComponent.lowercased()

        let found = candidates.contains { existing in
            if let paired, existing.pairedVideo != paired { return false }
            guard Self.sameDate(expected, existing.date) else { return false }
            if existing.edited { return true }
            if isVideo {
                return info.duration > 0 && abs(existing.duration - info.duration) <= 0.5
            }
            // L'orientation peut échanger largeur et hauteur selon qui la lit : on compare sans ordre.
            return info.width > 0 && info.height > 0
                && min(info.width, info.height) == min(existing.width, existing.height)
                && max(info.width, info.height) == max(existing.width, existing.height)
        }
        if !found {
            log("\(url.lastPathComponent) : même nom qu'un élément de la photothèque, mais date, dimensions ou durée différentes. Importé.")
        }
        return found
    }

    /// Repli quand aucun élément ne porte le nom du fichier entrant.
    ///
    /// Pour certaines images (reçues par messagerie, par exemple), Photos n'enregistre pas le nom du
    /// fichier comme nom d'origine mais un identifiant du type « 34869bea-….jpg ». La comparaison par
    /// nom ne les retrouve donc jamais. On accepte alors, uniquement parmi les éléments ainsi nommés,
    /// celui qui a exactement la même date (à 1 s près, sans tolérance de fuseau) et les mêmes dimensions.
    /// Les éléments au nom normal sont exclus de ce repli : deux photos différentes prises dans la même
    /// seconde ont les mêmes dimensions, et seul leur nom les distingue.
    private func isRenamedDuplicate(isVideo: Bool, paired: Bool, expected: ExpectedDate, info: FileInfo) -> Bool {
        guard !isVideo, !paired, case .exact(let t) = expected, info.width > 0, info.height > 0 else { return false }
        return renamed.contains { existing in
            !existing.isVideo && !existing.edited && abs(existing.date - t) <= 1
                && min(info.width, info.height) == min(existing.width, existing.height)
                && max(info.width, info.height) == max(existing.width, existing.height)
        }
    }

    /// Compare la date attendue d'un fichier entrant à celle d'un élément existant, à 1 s près
    /// (l'EXIF est à la seconde, la photothèque garde parfois les fractions).
    ///
    /// La date d'un élément de la photothèque est un instant absolu. Celle d'un fichier entrant l'est
    /// aussi pour une vidéo ou une date de manifeste : on exige alors l'égalité. L'EXIF d'une image,
    /// lui, donne une heure locale, souvent sans décalage horaire, et même quand le décalage est écrit
    /// rien ne garantit que l'élément existant a été daté avec. Plutôt que de deviner un fuseau, on
    /// n'en suppose aucun : l'écart entre l'heure locale EXIF (lue comme de l'UTC) et l'instant existant
    /// doit être un décalage horaire possible, c'est-à-dire un multiple exact de 15 minutes d'au plus 14 h.
    /// Deux photos différentes de même nom et de mêmes dimensions ne passent ce test que si elles ont été
    /// prises à moins de 14 h d'intervalle et à la même seconde du quart d'heure : pratiquement jamais.
    private static func sameDate(_ expected: ExpectedDate, _ existing: TimeInterval) -> Bool {
        switch expected {
        case .exact(let t):
            return abs(existing - t) <= 1
        case .wallClock(let t):
            let diff = existing - t
            guard abs(diff) <= 14 * 3600 + 1 else { return false }
            return abs(diff - (diff / 900).rounded() * 900) <= 1
        }
    }

    private func skipDuplicate(_ urls: URL...) {
        log("Doublon sauté : \(urls.map(\.lastPathComponent).joined(separator: " + "))")
        for url in urls { cleanup(url) }
    }

    // MARK: - Regroupement des fichiers

    private func listFiles(in dir: URL) -> [URL] {
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        let all = enumerator.allObjects.compactMap { $0 as? URL }
        return all.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    }

    /// Associe IMG_1234.HEIC + IMG_1234.MOV en Live Photo ; le reste est importé seul.
    private func buildItems(in dir: URL) -> (items: [Item], skipped: [URL]) {
        var images: [String: [URL]] = [:]
        var videos: [String: [URL]] = [:]
        var skipped: [URL] = []

        for url in listFiles(in: dir) {
            let ext = url.pathExtension.lowercased()
            let key = url.deletingPathExtension().path
            if Self.imageExts.contains(ext) {
                images[key, default: []].append(url)
            } else if Self.videoExts.contains(ext) {
                videos[key, default: []].append(url)
            } else {
                skipped.append(url)
            }
        }

        var items: [Item] = []
        for key in Set(images.keys).union(videos.keys) {
            var imgs = (images[key] ?? []).sorted { $0.path < $1.path }
            var vids = (videos[key] ?? []).sorted { $0.path < $1.path }
            if !imgs.isEmpty, let movIndex = vids.firstIndex(where: { $0.pathExtension.lowercased() == "mov" }) {
                items.append(Item(photo: imgs.removeFirst(), video: vids.remove(at: movIndex), paired: true))
            }
            items += imgs.map { Item(photo: $0) }
            items += vids.map { Item(video: $0) }
        }
        items.sort { $0.name < $1.name }
        return (items, skipped)
    }

    // MARK: - Import

    private func importItem(_ item: Item, batch: String, dates: [String: Date], result: inout BatchResult) async {
        if item.paired, let photo = item.photo, let video = item.video {
            let info = inspect(photo: photo, dates: dates)
            if isDuplicate(photo, pairedVideo: video, isVideo: false, info: info) {
                skipDuplicate(photo, video)
                result.duplicates += 1
                return
            }
            do {
                try await create(photo: photo, video: video, paired: true, date: info.fallback)
                result.livePhotos += 1
                cleanup(photo, video)
                return
            } catch {
                // Pas une vraie paire Live Photo : on importe les deux fichiers séparément pour ne rien perdre.
                log("Paire Live Photo refusée pour \(photo.lastPathComponent) : \(error.localizedDescription)")
                result.brokenLivePairs.append(photo.lastPathComponent)
                await importSingle(photo: photo, video: nil, batch: batch, dates: dates, result: &result)
                await importSingle(photo: nil, video: video, batch: batch, dates: dates, result: &result)
                return
            }
        }
        await importSingle(photo: item.photo, video: item.video, batch: batch, dates: dates, result: &result)
    }

    private func importSingle(photo: URL?, video: URL?, batch: String, dates: [String: Date], result: inout BatchResult) async {
        guard let url = photo ?? video else { return }
        let info = photo != nil
            ? inspect(photo: url, dates: dates)
            : await inspect(video: url, dates: dates)
        if isDuplicate(url, isVideo: photo == nil, info: info) {
            skipDuplicate(url)
            result.duplicates += 1
            return
        }
        do {
            try await create(photo: photo, video: video, paired: false, date: info.fallback)
            if photo != nil { result.photos += 1 } else { result.videos += 1 }
            cleanup(url)
        } catch {
            log("ÉCHEC \(url.lastPathComponent) : \(error.localizedDescription)")
            result.failed.append(url.lastPathComponent)
            let dest = failedDir.appendingPathComponent(batch, isDirectory: true)
            try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
            try? fm.moveItem(at: url, to: dest.appendingPathComponent(url.lastPathComponent))
        }
    }

    private func create(photo: URL?, video: URL?, paired: Bool, date: Date?) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            if let photo {
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = true
                options.originalFilename = photo.lastPathComponent
                request.addResource(with: .photo, fileURL: photo, options: options)
            }
            if let video {
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = true
                options.originalFilename = video.lastPathComponent
                request.addResource(with: paired ? .pairedVideo : .video, fileURL: video, options: options)
            }
            if let date {
                request.creationDate = date
            }
        }
    }

    private func cleanup(_ urls: URL...) {
        for url in urls where fm.fileExists(atPath: url.path) {
            try? fm.removeItem(at: url)
        }
    }

    // MARK: - Dates et dimensions

    /// Lit la date de prise de vue et les dimensions d'une image.
    /// Si l'image porte déjà sa date, Photos la lit toute seule (`fallback` reste nil) ;
    /// sinon on impose la date de modification du fichier d'origine, donnée par le manifeste.
    private func inspect(photo: URL, dates: [String: Date]) -> FileInfo {
        var info = FileInfo()
        var internalDate: Any?
        if let source = CGImageSourceCreateWithURL(photo as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            info.width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
            info.height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
            let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            internalDate = exif?[kCGImagePropertyExifDateTimeOriginal]
                ?? exif?[kCGImagePropertyExifDateTimeDigitized]
                ?? tiff?[kCGImagePropertyTIFFDateTime]
        }
        if let internalDate {
            // Date illisible : on ne sait pas ce que Photos en fera, donc pas de comparaison possible.
            if let text = internalDate as? String, let date = Self.exifFormatter.date(from: text) {
                info.expected = .wallClock(date.timeIntervalSince1970)
            }
        } else if let date = dates[photo.lastPathComponent] {
            info.fallback = date
            info.expected = .exact(date.timeIntervalSince1970)
        }
        return info
    }

    private func inspect(video: URL, dates: [String: Date]) async -> FileInfo {
        var info = FileInfo()
        let asset = AVURLAsset(url: video)
        if let duration = try? await asset.load(.duration), duration.isNumeric {
            info.duration = duration.seconds
        }
        if let item = try? await asset.load(.creationDate), let date = try? await item.load(.dateValue) {
            info.expected = .exact(date.timeIntervalSince1970)
        } else if let date = dates[video.lastPathComponent] {
            info.fallback = date
            info.expected = .exact(date.timeIntervalSince1970)
        }
        return info
    }

    // MARK: - Journal

    private func log(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: logURL)
        }
    }
}
