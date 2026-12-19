import Foundation

/// Version affichée en bas des deux apps, pour savoir quelle version tourne de chaque côté.
/// Elle vient de MARKETING_VERSION et CURRENT_PROJECT_VERSION, à garder identiques dans les deux projets.
enum AppVersion {
    static var text: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(version) (\(build))"
    }
}
