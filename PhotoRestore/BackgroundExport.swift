import BackgroundTasks
import Foundation

/// Export poursuivi en arrière-plan (iOS 26 et suivants).
///
/// iOS suspend une app quelques secondes après qu'elle a quitté l'écran. Une « tâche poursuivie »
/// (`BGContinuedProcessingTask`) lève cette limite pour un travail que l'utilisateur vient de lancer
/// lui-même : ici, l'export qu'il autorise sur l'iPhone. Le système affiche alors sa progression, et
/// l'utilisateur peut changer d'app ou verrouiller l'écran.
///
/// Rien n'en dépend : si la tâche est refusée ou interrompue, l'export continue tant que l'app est à
/// l'écran, et reprend à son retour. Avant iOS 26, cette classe ne fait rien.
@MainActor
final class BackgroundExport {
    static let shared = BackgroundExport()

    /// La tâche en cours, gardée sans son type pour compiler avant iOS 26.
    private var task: AnyObject?
    private var wanted = false
    private var submitted = false
    private var title = ""
    private var subtitle = ""
    private var received: Int64 = 0
    private var prepared: Int64 = 0
    private var total: Int64 = 0
    /// Octets déjà partis vers le Mac au moment où le nombre d'éléments reçus a changé.
    private var bytesAtLastReceipt: Int64 = 0

    /// Trace dans `log.txt`, pour savoir après coup ce qu'iOS a décidé.
    private func log(_ message: String) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("log.txt")
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    /// Vrai tant qu'iOS laisse l'export tourner hors de l'écran.
    var running: Bool { task != nil }

    /// À appeler depuis un geste de l'utilisateur, app à l'écran.
    func begin(title: String, subtitle: String) {
        wanted = true
        self.title = title
        self.subtitle = subtitle
        submit()
    }

    /// L'app revient à l'écran : si iOS avait arrêté la tâche, on la redemande.
    func resumeIfWanted() {
        if wanted, task == nil, !submitted { submit() }
    }

    /// `received` : éléments reçus par le Mac ; `prepared` : éléments préparés sur l'iPhone.
    func update(received: Int, prepared: Int, total: Int, subtitle: String) {
        if Int64(received) != self.received { bytesAtLastReceipt = MacPresence.servedBytes }
        self.received = Int64(received)
        self.prepared = max(self.prepared, Int64(prepared))
        self.total = Int64(total)
        self.subtitle = subtitle
        report()
    }

    func end(success: Bool) {
        wanted = false
        submitted = false
        guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
        self.task = nil
        task.setTaskCompleted(success: success)
        log("Arrière-plan : tâche terminée")
    }

    private func submit() {
        guard #available(iOS 26.0, *), let bundle = Bundle.main.bundleIdentifier else { return }
        // Un identifiant par demande : en enregistrer un deux fois fait tuer l'app par le système.
        let identifier = "\(bundle).export.\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            guard let task = task as? BGContinuedProcessingTask else { return }
            MainActor.assumeIsolated {
                guard let self else { task.setTaskCompleted(success: false); return }
                self.submitted = false
                guard self.wanted else { task.setTaskCompleted(success: true); return }
                self.task = task
                self.log("Arrière-plan : tâche acceptée par iOS, l'export peut continuer hors de l'écran")
                task.expirationHandler = { [weak self] in
                    // iOS reprend la main (ressources, ou arrêt demandé par l'utilisateur) : l'export
                    // s'arrêtera avec l'app et reprendra à son retour à l'écran.
                    Task { @MainActor in
                        guard let self, let current = self.task as? BGContinuedProcessingTask, current === task else { return }
                        self.task = nil
                        self.log("Arrière-plan : tâche arrêtée par iOS, l'export reprendra au retour de l'app à l'écran")
                        current.setTaskCompleted(success: false)
                    }
                }
                self.report()
            }
        }
        guard registered else { log("Arrière-plan : identifiant de tâche refusé par iOS"); return }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: subtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            submitted = true
        } catch {
            submitted = false
            log("Arrière-plan : demande refusée par iOS (\(error.localizedDescription))")
        }
    }

    private func report() {
        guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
        // iOS interrompt une tâche dont la progression ne bouge plus. Or le nombre d'éléments reçus
        // reste fixe pendant que l'iPhone prépare un lot, puis pendant que le Mac le copie. La
        // progression annoncée avance donc aussi avec la préparation et avec les octets envoyés
        // (un cran par mégaoctet, moins d'un élément au total pour ne jamais reculer ensuite).
        let megabytes = min((MacPresence.servedBytes - bytesAtLastReceipt) / 1_048_576, 999)
        let whole = max(total, 1) * 2000
        task.progress.totalUnitCount = whole
        task.progress.completedUnitCount = min(received * 1000 + prepared * 1000 + megabytes, whole)
        task.updateTitle(title, subtitle: subtitle)
    }
}
