import Foundation
import FritzUpdates

enum UpdatePreferences {
    static let key = "updateChannel"
    static let channels: [AppUpdateChannel] = [.release, .beta]

    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "Unknown"
        let build = info?["CFBundleVersion"] as? String ?? "Unknown"
        return "\(version) (build \(build))"
    }

    static func initialChannel(
        defaults: UserDefaults = .standard,
        distribution: String? = Bundle.main.object(forInfoDictionaryKey: "TartyTimeUpdateChannel") as? String
    ) -> AppUpdateChannel {
        if let saved = channels.first(where: { $0.rawValue == defaults.string(forKey: key) }) {
            return saved
        }
        // The local Release build shares the distribution ID. Leave the first
        // channel choice to the first signed download or an explicit preference.
        guard let initial = channels.first(where: { $0.rawValue == distribution }) else { return .release }
        defaults.set(initial.rawValue, forKey: key)
        return initial
    }
}
