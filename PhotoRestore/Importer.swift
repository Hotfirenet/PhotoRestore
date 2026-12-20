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
    /// Métadonnées d'un export (photorestore.json) : « appliquées », « ignorées » (pas d'accès complet), ou nil s'il n'y en avait pas.
    var metadata: String?
    /// Éléments marqués comme favoris (importés ou déjà présents).
    var favorites = 0
    /// Ajouts d'éléments à des albums.
    var albumEntries = 0
    /// Albums qu'il a fallu créer.
    var albumsCreated: [String] = []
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
        metadata = try c.decodeIfPresent(String.self, forKey: .metadata)
        favorites = try c.decodeIfPresent(Int.self, forKey: .favorites) ?? 0
        albumEntries = try c.decodeIfPresent(Int.self, forKey: .albumEntries) ?? 0
        albumsCreated = try c.decodeIfPresent([String].self, forKey: .albumsCreated) ?? []
    }
}

@MainActor
final class Importer: ObservableObject {
    @Published var authorized = true
    /// Vrai si l'app a l'accès complet à la photothèque et peut donc repérer les doublons.
    @Published var detection = false
    @Published var statusLine = String(localized: "Starting…")
    @Published var currentBatch: String?
    @Published var done = 0
    @Published var total = 0
    @Published var totalImported = 0
    @Published var totalFailed = 0
    @Published var totalDuplicates = 0
    @Published var finishedBatches: [String] = []
    /// Éléments envoyés au Mac par l'export en cours ou le dernier terminé.
    @Published var totalExported = 0
    @Published var exporting = false
    /// Un Mac demande un export : l'utilisateur doit l'accepter sur l'iPhone, une fois par lancement
    /// de l'app. Connaître le code ne suffit pas à emporter toute la photothèque.
    @Published var exportRequestPending = false
    private var exportAllowed = false
    private var exportRefused = false

    func answerExportRequest(allow: Bool) {
        exportRequestPending = false
        if allow {
            exportAllowed = true
            // Ce geste de l'utilisateur est ce qui autorise iOS à laisser l'export tourner hors de l'écran.
            BackgroundExport.shared.begin(title: String(localized: "Export to the Mac"),
                                          subtitle: String(localized: "Preparing…"))
        } else {
            exportRefused = true
        }
    }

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
                statusLine = String(localized: "Access to photos denied. In Settings > PhotoRestore > Photos, choose “Full Access” (or “Add Photos Only”, without duplicate detection), then relaunch the app.")
                return
            }
            await loop()
        }
    }

    private func loop() async {
        let worker = Worker()
        await worker.prepare()
        await worker.prepareExport()
        statusLine = String(localized: "Waiting for the Mac (import or export)…")
        while true {
            guard let batch = await worker.nextReadyBatch() else {
                // Une demande d'export attend l'accord de l'utilisateur.
                if await worker.hasExportRequest(), !exportAllowed {
                    if exportRefused {
                        await worker.dropExportRequest()
                        statusLine = String(localized: "Export refused on this iPhone. Close and reopen the app to allow one.")
                    } else {
                        #if DEBUG
                        // `-PRAutoAllowExport 1` : essais automatisés, versions de développement seulement.
                        if UserDefaults.standard.bool(forKey: "PRAutoAllowExport") { answerExportRequest(allow: true); continue }
                        #endif
                        exportRequestPending = true
                        statusLine = String(localized: "A Mac is asking to export your photos: answer on this screen.")
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    continue
                }
                // Pas de lot à importer : on fait avancer l'export s'il y en a un.
                let step = await worker.exportStep { d, t in
                    await MainActor.run {
                        self.currentBatch = "export"
                        self.done = d
                        self.total = t
                        BackgroundExport.shared.update(received: self.totalExported, prepared: d, total: t,
                                                       subtitle: String(localized: "\(self.totalExported) / \(t) received by the Mac"))
                    }
                }
                if let step {
                    statusLine = step.line
                    totalExported = step.exported
                    if step.active {
                        BackgroundExport.shared.update(received: step.exported, prepared: done, total: max(total, step.exported),
                                                       subtitle: String(localized: "\(step.exported) / \(total) received by the Mac"))
                    } else {
                        BackgroundExport.shared.end(success: true)
                    }
                    exporting = step.active
                    if !step.active { currentBatch = nil }
                    if step.worked { continue }
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            currentBatch = batch
            done = 0
            total = 0
            // L'index est refait à chaque lot : il tient compte de ce que les lots précédents ont ajouté.
            statusLine = String(localized: "Analyzing the photo library…")
            detection = await worker.buildIndex()
            statusLine = String(localized: "Importing batch \(batch)…")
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
            statusLine = String(localized: "Batch \(batch) done. Waiting for the next one…")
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

    /// Ce qui accompagne un lot pendant son import.
    private struct LotContext {
        /// Dates du manifeste, par nom de fichier.
        var dates: [String: Date] = [:]
        /// Métadonnées d'export, par nom de fichier en minuscules.
        var meta: [String: LotMetadata.Item] = [:]
        /// Vrai si favoris et albums peuvent être remis (accès complet).
        var apply = false
        /// Éléments déjà présents à marquer comme favoris.
        var favorites: [String] = []
        /// Éléments à ranger, par album : la clé est le chemin de l'album, dossiers puis nom.
        var albums: [[String]: [String]] = [:]
    }

    /// Un élément déjà présent dans la photothèque, réduit à ce qui sert à la comparaison.
    private struct Existing {
        var id: String
        var favorite: Bool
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

    let fm = FileManager.default
    let docs: URL
    /// Export en cours (voir Export.swift).
    var exportJob: ExportJob?
    /// Dossiers de chaque album déjà rencontré pendant un export (voir `folders(of:)`).
    var folderCache: [String: [String]] = [:]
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
        // Le nom du lot sert à construire le dossier qu'on vide ensuite : un nom vide, caché ou « .. »
        // (un fichier « ...ready ») désignerait autre chose que le lot.
        return names.filter { $0.hasSuffix(".ready") }.sorted()
            .map { String($0.dropLast(".ready".count)) }
            .first { name in
                guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/") else { return false }
                var isDirectory: ObjCBool = false
                return fm.fileExists(atPath: inbox.appendingPathComponent(name + ".ready").path, isDirectory: &isDirectory) && !isDirectory.boolValue
            }
    }

    func process(batch: String, progress: @Sendable (Int, Int) async -> Void) async -> BatchResult {
        let dir = inbox.appendingPathComponent(batch, isDirectory: true)
        let readyURL = inbox.appendingPathComponent(batch + ".ready")
        var result = BatchResult(batch: batch)

        // Manifeste : une ligne « #id<TAB>identifiant de l'envoi », puis « nom<TAB>date de modification (epoch) »
        // par fichier, utilisée quand le fichier n'a pas de date interne.
        var ctx = LotContext()
        if let text = try? String(contentsOf: readyURL, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t")
                if parts.count == 2, parts[0] == "#id" {
                    result.runId = String(parts[1])
                } else if parts.count == 2, let t = TimeInterval(parts[1]) {
                    ctx.dates[String(parts[0])] = Date(timeIntervalSince1970: t)
                }
            }
        }

        // Métadonnées d'un export : dates, favoris et albums d'origine.
        let metaURL = dir.appendingPathComponent(LotMetadata.fileName)
        // Ce fichier vient d'un dossier de sauvegarde, pas forcément de confiance : on ne lit pas un
        // fichier démesuré, et un élément ne peut pas faire créer des albums sans fin.
        let metaSize = (try? fm.attributesOfItem(atPath: metaURL.path)[.size] as? NSNumber)?.intValue ?? 0
        if metaSize <= 32 << 20, let data = try? Data(contentsOf: metaURL), let metadata = try? JSONDecoder().decode(LotMetadata.self, from: data) {
            for item in metadata.items {
                for file in item.files { ctx.meta[file.lowercased()] = item }
            }
            ctx.apply = index != nil
            result.metadata = ctx.apply ? "appliquées" : "ignorées"
            log("Lot \(batch) : métadonnées d'export pour \(metadata.items.count) éléments, favoris et albums \(ctx.apply ? "remis" : "ignorés (accès complet aux photos non accordé)")")
        }
        try? fm.removeItem(at: metaURL)

        let (items, skipped) = buildItems(in: dir)
        result.total = items.count
        result.skipped = skipped.count
        for url in skipped { try? fm.removeItem(at: url) }
        log("Lot \(batch) : \(items.count) éléments, \(skipped.count) fichiers ignorés, détection des doublons \(index == nil ? "inactive" : "active")")

        for (index, item) in items.enumerated() {
            await importItem(item, batch: batch, ctx: &ctx, result: &result)
            if index % 5 == 0 || index == items.count - 1 {
                await progress(index + 1, items.count)
            }
        }

        await applyMetadata(ctx, result: &result)

        if let data = try? JSONEncoder().encode(result) {
            try? data.write(to: doneDir.appendingPathComponent(batch + ".json"), options: .atomic)
        }
        try? fm.removeItem(at: readyURL)
        try? fm.removeItem(at: dir)
        log("Lot \(batch) terminé : \(result.photos) photos, \(result.livePhotos) Live Photos, \(result.videos) vidéos, \(result.duplicates) doublons sautés, \(result.failed.count) échecs, \(result.favorites) favoris, \(result.albumEntries) ajouts à des albums")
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
                    id: asset.localIdentifier,
                    favorite: asset.isFavorite,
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
    private func isDuplicate(_ url: URL, pairedVideo: URL? = nil, isVideo: Bool, info: FileInfo) -> Existing? {
        guard let index, let expected = info.expected else { return nil }
        let candidates = (index[url.lastPathComponent.lowercased()] ?? []).filter { $0.isVideo == isVideo }
        guard !candidates.isEmpty else {
            return isRenamedDuplicate(isVideo: isVideo, paired: pairedVideo != nil, expected: expected, info: info)
        }
        let paired = pairedVideo?.lastPathComponent.lowercased()

        let found = candidates.first { existing in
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
        if found == nil {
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
    private func isRenamedDuplicate(isVideo: Bool, paired: Bool, expected: ExpectedDate, info: FileInfo) -> Existing? {
        guard !isVideo, !paired, case .exact(let t) = expected, info.width > 0, info.height > 0 else { return nil }
        return renamed.first { existing in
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

    private func importItem(_ item: Item, batch: String, ctx: inout LotContext, result: inout BatchResult) async {
        if item.paired, let photo = item.photo, let video = item.video {
            let meta = ctx.meta[photo.lastPathComponent.lowercased()]
            let info = inspect(photo: photo, dates: ctx.dates, meta: meta)
            if let existing = isDuplicate(photo, pairedVideo: video, isVideo: false, info: info) {
                skipDuplicate(photo, video)
                result.duplicates += 1
                note(existing: existing, meta: meta, ctx: &ctx)
                return
            }
            do {
                let id = try await create(photo: photo, video: video, paired: true, date: info.fallback, meta: ctx.apply ? meta : nil)
                result.livePhotos += 1
                note(created: id, meta: meta, ctx: &ctx, result: &result)
                cleanup(photo, video)
                return
            } catch {
                // Pas une vraie paire Live Photo : on importe les deux fichiers séparément pour ne rien perdre.
                log("Paire Live Photo refusée pour \(photo.lastPathComponent) : \(error.localizedDescription)")
                result.brokenLivePairs.append(photo.lastPathComponent)
                await importSingle(photo: photo, video: nil, batch: batch, ctx: &ctx, result: &result)
                await importSingle(photo: nil, video: video, batch: batch, ctx: &ctx, result: &result)
                return
            }
        }
        await importSingle(photo: item.photo, video: item.video, batch: batch, ctx: &ctx, result: &result)
    }

    private func importSingle(photo: URL?, video: URL?, batch: String, ctx: inout LotContext, result: inout BatchResult) async {
        guard let url = photo ?? video else { return }
        let meta = ctx.meta[url.lastPathComponent.lowercased()]
        let info = photo != nil
            ? inspect(photo: url, dates: ctx.dates, meta: meta)
            : await inspect(video: url, dates: ctx.dates, meta: meta)
        if let existing = isDuplicate(url, isVideo: photo == nil, info: info) {
            skipDuplicate(url)
            result.duplicates += 1
            note(existing: existing, meta: meta, ctx: &ctx)
            return
        }
        do {
            let id = try await create(photo: photo, video: video, paired: false, date: info.fallback, meta: ctx.apply ? meta : nil)
            if photo != nil { result.photos += 1 } else { result.videos += 1 }
            note(created: id, meta: meta, ctx: &ctx, result: &result)
            cleanup(url)
        } catch {
            log("ÉCHEC \(url.lastPathComponent) : \(error.localizedDescription)")
            result.failed.append(url.lastPathComponent)
            let dest = failedDir.appendingPathComponent(batch, isDirectory: true)
            try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
            try? fm.moveItem(at: url, to: dest.appendingPathComponent(url.lastPathComponent))
        }
    }

    /// Crée l'élément et renvoie son identifiant dans la photothèque.
    /// Avec des métadonnées d'export, l'élément retrouve aussi son état de favori et de masqué.
    private func create(photo: URL?, video: URL?, paired: Bool, date: Date?, meta: LotMetadata.Item?) async throws -> String? {
        final class Box: @unchecked Sendable { var id: String? }
        let box = Box()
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
            if let meta {
                if meta.favorite { request.isFavorite = true }
                if meta.hidden { request.isHidden = true }
            }
            box.id = request.placeholderForCreatedAsset?.localIdentifier
        }
        return box.id
    }

    // MARK: - Favoris et albums

    /// Note ce qu'il faudra faire, en fin de lot, d'un élément qui vient d'être créé.
    private func note(created id: String?, meta: LotMetadata.Item?, ctx: inout LotContext, result: inout BatchResult) {
        guard ctx.apply, let meta, let id else { return }
        if meta.favorite { result.favorites += 1 }
        for album in meta.albumTargets { ctx.albums[album, default: []].append(id) }
    }

    /// Un doublon n'est pas réimporté, mais l'élément déjà présent retrouve quand même ses albums et
    /// son état de favori : on peut ainsi rejouer un export sur une photothèque déjà restaurée.
    /// Rien n'est jamais retiré : ni favori, ni album, et l'état « masqué » d'un élément existant n'est pas touché.
    private func note(existing: Existing, meta: LotMetadata.Item?, ctx: inout LotContext) {
        guard ctx.apply, let meta else { return }
        if meta.favorite, !existing.favorite { ctx.favorites.append(existing.id) }
        for album in meta.albumTargets { ctx.albums[album, default: []].append(existing.id) }
    }

    private func fetchOptionsIncludingHidden() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        return options
    }

    /// En fin de lot : marque les favoris et range les éléments dans leurs albums.
    /// Un album existant de même nom est réutilisé, sinon il est créé.
    private func applyMetadata(_ ctx: LotContext, result: inout BatchResult) async {
        guard ctx.apply else { return }

        if !ctx.favorites.isEmpty {
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: ctx.favorites, options: fetchOptionsIncludingHidden())
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    assets.enumerateObjects { asset, _, _ in
                        PHAssetChangeRequest(for: asset).isFavorite = true
                    }
                }
                result.favorites += assets.count
            } catch {
                log("Favoris non remis : \(error.localizedDescription)")
            }
        }

        for (path, ids) in ctx.albums.sorted(by: { $0.key.joined(separator: "/") < $1.key.joined(separator: "/") }) {
            guard let name = path.last else { continue }
            let title = path.joined(separator: " / ")
            do {
                // Sans dossier : un album de ce nom, où qu'il soit, est réutilisé. Avec dossiers : on
                // retrouve ou on recrée la suite de dossiers, et l'album est cherché dans le dernier.
                let folder = try await folder(at: Array(path.dropLast()))
                var album = folder.map { findAlbum(name, in: $0) } ?? findAlbum(name)
                if album == nil {
                    final class Box: @unchecked Sendable { var id: String? }
                    let box = Box()
                    try await PHPhotoLibrary.shared().performChanges {
                        let created = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
                            .placeholderForCreatedAssetCollection
                        box.id = created.localIdentifier
                        if let folder {
                            PHCollectionListChangeRequest(for: folder)?.addChildCollections([created] as NSArray)
                        }
                    }
                    if let id = box.id {
                        album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
                    }
                    result.albumsCreated.append(title)
                    log("Album créé : \(title)")
                }
                guard let album else { continue }
                // Ne pas rajouter ce qui est déjà dans l'album.
                var present = Set<String>()
                PHAsset.fetchAssets(in: album, options: fetchOptionsIncludingHidden()).enumerateObjects { asset, _, _ in
                    present.insert(asset.localIdentifier)
                }
                let missing = Array(Set(ids).subtracting(present))
                guard !missing.isEmpty else { continue }
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: missing, options: fetchOptionsIncludingHidden())
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCollectionChangeRequest(for: album)?.addAssets(assets)
                }
                result.albumEntries += assets.count
                log("Album « \(title) » : \(assets.count) éléments ajoutés")
            } catch {
                log("Album « \(title) » non complété : \(error.localizedDescription)")
            }
        }
    }

    /// Retrouve, ou crée, la suite de dossiers d'albums donnée. Renvoie nil pour le niveau principal.
    private func folder(at names: [String]) async throws -> PHCollectionList? {
        var current: PHCollectionList?
        for name in names {
            let children = current.map { PHCollection.fetchCollections(in: $0, options: nil) }
                ?? PHCollectionList.fetchTopLevelUserCollections(with: nil)
            var found: PHCollectionList?
            children.enumerateObjects { collection, _, stop in
                if let list = collection as? PHCollectionList, list.collectionListType == .folder, list.localizedTitle == name {
                    found = list
                    stop.pointee = true
                }
            }
            if found == nil {
                final class Box: @unchecked Sendable { var id: String? }
                let box = Box()
                let parent = current
                try await PHPhotoLibrary.shared().performChanges {
                    let created = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: name)
                        .placeholderForCreatedCollectionList
                    box.id = created.localIdentifier
                    if let parent {
                        PHCollectionListChangeRequest(for: parent)?.addChildCollections([created] as NSArray)
                    }
                }
                if let id = box.id {
                    found = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [id], options: nil).firstObject
                }
                log("Dossier d'albums créé : \(name)")
            }
            guard let found else { throw NSError(domain: "PhotoRestore", code: 1, userInfo: [NSLocalizedDescriptionKey: "dossier « \(name) » introuvable après création"]) }
            current = found
        }
        return current
    }

    private func findAlbum(_ title: String, in folder: PHCollectionList) -> PHAssetCollection? {
        var found: PHAssetCollection?
        PHCollection.fetchCollections(in: folder, options: nil).enumerateObjects { collection, _, stop in
            if let album = collection as? PHAssetCollection, album.localizedTitle == title {
                found = album
                stop.pointee = true
            }
        }
        return found
    }

    private func findAlbum(_ title: String) -> PHAssetCollection? {
        var found: PHAssetCollection?
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { collection, _, stop in
            if collection.localizedTitle == title {
                found = collection
                stop.pointee = true
            }
        }
        return found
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
    private func inspect(photo: URL, dates: [String: Date], meta: LotMetadata.Item?) -> FileInfo {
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
        if let date = meta?.date {
            // Export PhotoRestore : la date d'origine est connue exactement, on l'impose.
            info.fallback = Date(timeIntervalSince1970: date)
            info.expected = .exact(date)
        } else if let internalDate {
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

    private func inspect(video: URL, dates: [String: Date], meta: LotMetadata.Item?) async -> FileInfo {
        var info = FileInfo()
        let asset = AVURLAsset(url: video)
        if let duration = try? await asset.load(.duration), duration.isNumeric {
            info.duration = duration.seconds
        }
        if let date = meta?.date {
            info.fallback = Date(timeIntervalSince1970: date)
            info.expected = .exact(date)
        } else if let item = try? await asset.load(.creationDate), let date = try? await item.load(.dateValue) {
            info.expected = .exact(date.timeIntervalSince1970)
        } else if let date = dates[video.lastPathComponent] {
            info.fallback = date
            info.expected = .exact(date.timeIntervalSince1970)
        }
        return info
    }

    // MARK: - Journal

    func log(_ message: String) {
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
