import AVFoundation
import Foundation
import ImageIO
import Photos
import UIKit

/// Résultat d'un lot, écrit dans Documents/done/<lot>.json pour que le Mac sache que c'est fini.
struct BatchResult: Codable {
    var batch: String
    var total = 0
    var photos = 0
    var livePhotos = 0
    var videos = 0
    var skipped = 0
    var brokenLivePairs: [String] = []
    var failed: [String] = []
}

@MainActor
final class Importer: ObservableObject {
    @Published var authorized = true
    @Published var statusLine = "Démarrage…"
    @Published var currentBatch: String?
    @Published var done = 0
    @Published var total = 0
    @Published var totalImported = 0
    @Published var totalFailed = 0
    @Published var finishedBatches: [String] = []

    private var started = false

    func start() {
        guard !started else { return }
        started = true
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            authorized = (status == .authorized)
            guard authorized else {
                statusLine = "Accès aux photos refusé. Autorise « Ajouter des photos » dans Réglages > PhotoRestore, puis relance l'app."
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
            statusLine = "Import du lot \(batch)…"
            let result = await worker.process(batch: batch) { d, t in
                await MainActor.run {
                    self.done = d
                    self.total = t
                }
            }
            totalImported += result.photos + result.livePhotos + result.videos
            totalFailed += result.failed.count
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

        // Manifeste : « nom<TAB>date de modification (epoch) », utilisé quand le fichier n'a pas de date interne.
        var dates: [String: Date] = [:]
        if let text = try? String(contentsOf: readyURL, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t")
                if parts.count == 2, let t = TimeInterval(parts[1]) {
                    dates[String(parts[0])] = Date(timeIntervalSince1970: t)
                }
            }
        }

        let (items, skipped) = buildItems(in: dir)
        result.total = items.count
        result.skipped = skipped.count
        for url in skipped { try? fm.removeItem(at: url) }
        log("Lot \(batch) : \(items.count) éléments, \(skipped.count) fichiers ignorés")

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
        log("Lot \(batch) terminé : \(result.photos) photos, \(result.livePhotos) Live Photos, \(result.videos) vidéos, \(result.failed.count) échecs")
        return result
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
            let date = await fallbackDate(photo: photo, dates: dates)
            do {
                try await create(photo: photo, video: video, paired: true, date: date)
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
        let date = photo != nil
            ? await fallbackDate(photo: url, dates: dates)
            : await fallbackDate(video: url, dates: dates)
        do {
            try await create(photo: photo, video: video, paired: false, date: date)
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

    // MARK: - Dates

    /// Renvoie nil si la photo porte déjà sa date de prise de vue (Photos la lit toute seule),
    /// sinon la date de modification du fichier d'origine sur le disque.
    private func fallbackDate(photo: URL, dates: [String: Date]) async -> Date? {
        if let source = CGImageSourceCreateWithURL(photo as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
               exif[kCGImagePropertyExifDateTimeOriginal] != nil || exif[kCGImagePropertyExifDateTimeDigitized] != nil {
                return nil
            }
            if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any], tiff[kCGImagePropertyTIFFDateTime] != nil {
                return nil
            }
        }
        return dates[photo.lastPathComponent]
    }

    private func fallbackDate(video: URL, dates: [String: Date]) async -> Date? {
        let asset = AVURLAsset(url: video)
        if let item = try? await asset.load(.creationDate), (try? await item.load(.dateValue)) != nil {
            return nil
        }
        return dates[video.lastPathComponent]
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
