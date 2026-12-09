import Foundation
import XCTest
@testable import KibitzSettings

/// Ticket #16's seam: `SharedSettings` is the unified Shell app's
/// in-process replacement for each old executable independently polling
/// `~/.kibitz/settings.json` on its own timer. The Settings panel calls
/// `update`, and every other in-process component (the glance scheduler,
/// the mic-activation controller) is notified synchronously, in the same
/// call -- not on its next poll tick.
final class SharedSettingsTests: XCTestCase {
    private func tempSettingsPath() -> String {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kibitz-shared-settings-tests-\(UUID().uuidString)")
        return dir.appendingPathComponent("settings.json").path
    }

    func testConstructingWithAMissingFileLoadsDefaults() {
        let shared = SharedSettings(path: tempSettingsPath())

        XCTAssertEqual(shared.current, Settings.default)
    }

    func testConstructingWithAnExistingFileLoadsItsContents() throws {
        let path = tempSettingsPath()
        let saved = Settings(glanceIntervalMinSeconds: 15, glanceIntervalMaxSeconds: 15, cooldownDurationSeconds: 60, micActivationMode: .liveMic)
        try SettingsStore.save(saved, to: path)

        let shared = SharedSettings(path: path)

        XCTAssertEqual(shared.current, saved)
    }

    func testUpdatePersistsToDiskAndUpdatesCurrent() throws {
        let path = tempSettingsPath()
        let shared = SharedSettings(path: path)
        let updated = Settings(glanceIntervalMinSeconds: 15, glanceIntervalMaxSeconds: 15, cooldownDurationSeconds: 60, micActivationMode: .doubleTapFn)

        try shared.update(updated)

        XCTAssertEqual(shared.current, updated)
        XCTAssertEqual(SettingsStore.load(from: path), updated)
    }

    func testUpdateNotifiesEverySubscriberSynchronouslyWithTheNewValue() throws {
        let shared = SharedSettings(path: tempSettingsPath())
        var firstReceived: Settings?
        var secondReceived: Settings?
        shared.subscribe { firstReceived = $0 }
        shared.subscribe { secondReceived = $0 }
        let updated = Settings(micActivationMode: .longPressFn)

        try shared.update(updated)

        XCTAssertEqual(firstReceived, updated)
        XCTAssertEqual(secondReceived, updated)
    }

    func testSubscribingDoesNotByItselfTriggerANotification() {
        let shared = SharedSettings(path: tempSettingsPath())
        var callCount = 0

        shared.subscribe { _ in callCount += 1 }

        XCTAssertEqual(callCount, 0)
    }
}
