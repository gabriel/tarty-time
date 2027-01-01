import FritzUpdates
import XCTest
@testable import TartyTimeApp

final class UpdatePreferencesTests: XCTestCase {
    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let suite = "TartyTime.UpdateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        body(defaults)
    }

    func testDistributionDeterminesFirstChannelOnly() {
        for first in UpdatePreferences.channels {
            withDefaults { defaults in
                let initial = UpdatePreferences.initialChannel(defaults: defaults, distribution: first.rawValue)
                XCTAssertEqual(initial, first)
                XCTAssertEqual(defaults.string(forKey: UpdatePreferences.key), first.rawValue)
                let other: AppUpdateChannel = first == .release ? .beta : .release
                XCTAssertEqual(UpdatePreferences.initialChannel(defaults: defaults, distribution: other.rawValue), first)
                defaults.set(other.rawValue, forKey: UpdatePreferences.key)
                XCTAssertEqual(UpdatePreferences.initialChannel(defaults: defaults, distribution: first.rawValue), other)
            }
        }
    }

    func testLocalBuildDoesNotPinAnInstallerChannel() {
        withDefaults { defaults in
            for distribution in [nil, "debug", "staging"] {
                XCTAssertEqual(UpdatePreferences.initialChannel(defaults: defaults, distribution: distribution), .release)
                XCTAssertNil(defaults.object(forKey: UpdatePreferences.key))
            }
            XCTAssertEqual(UpdatePreferences.initialChannel(defaults: defaults, distribution: "beta"), .beta)
        }
        XCTAssertFalse(AppUpdateConfiguration(infoDictionary: Bundle.main.infoDictionary).isConfigured)
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "TartyTimeUpdateChannel"))
    }

    func testOnlyBetaReceivesPrereleases() {
        XCTAssertEqual(UpdatePreferences.channels, [.release, .beta])
        XCTAssertEqual(AppUpdateChannel.release.allowedSparkleChannels, [])
        XCTAssertEqual(AppUpdateChannel.beta.allowedSparkleChannels, ["beta"])
        withDefaults { defaults in
            defaults.set("staging", forKey: UpdatePreferences.key)
            XCTAssertEqual(UpdatePreferences.initialChannel(defaults: defaults, distribution: "release"), .release)
        }
    }
}
