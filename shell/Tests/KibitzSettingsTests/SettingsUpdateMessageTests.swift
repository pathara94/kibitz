import XCTest
@testable import KibitzSettings

final class SettingsUpdateMessageTests: XCTestCase {
    func testBuildsASettingsUpdateMessageCarryingTheCooldownDuration() {
        let message = SettingsUpdateMessage.build(cooldownDurationSeconds: 45.0)

        XCTAssertEqual(message["type"] as? String, "settings_update")
        XCTAssertEqual(message["cooldown_duration_seconds"] as? Double, 45.0)
    }
}
