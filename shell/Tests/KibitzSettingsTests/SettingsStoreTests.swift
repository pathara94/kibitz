import Foundation
import XCTest
@testable import KibitzSettings

/// Ticket #13 seam 1: `Settings`/`SettingsStore` round-trip against a real
/// temp file path (never `~/.kibitz/`), with sensible defaults when the
/// file is missing or corrupt -- per kibitz-v0-spec.md's Cadence defaults
/// (120-480s glance interval, 600s cooldown) and tri-state mic-activation
/// default (double-tap Fn).
final class SettingsStoreTests: XCTestCase {
    private func tempSettingsPath() -> String {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kibitz-settings-tests-\(UUID().uuidString)")
        return dir.appendingPathComponent("settings.json").path
    }

    override func tearDown() {
        super.tearDown()
    }

    func testLoadingAMissingFileReturnsDefaults() {
        let path = tempSettingsPath() // never written

        let settings = SettingsStore.load(from: path)

        XCTAssertEqual(settings, Settings.default)
    }

    func testLoadingACorruptFileReturnsDefaultsRatherThanCrashing() throws {
        let path = tempSettingsPath()
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("not valid json at all {{{".utf8).write(to: URL(fileURLWithPath: path))

        let settings = SettingsStore.load(from: path)

        XCTAssertEqual(settings, Settings.default)
    }

    func testSavingThenLoadingRoundTripsAllFields() throws {
        let path = tempSettingsPath()
        let original = Settings(
            glanceIntervalMinSeconds: 30,
            glanceIntervalMaxSeconds: 90,
            cooldownDurationSeconds: 45,
            micActivationMode: .longPressFn
        )

        try SettingsStore.save(original, to: path)
        let loaded = SettingsStore.load(from: path)

        XCTAssertEqual(loaded, original)
    }

    func testRoundTripPreservesEachMicActivationModeCase() throws {
        for mode in [MicActivationMode.doubleTapFn, .longPressFn, .liveMic] {
            let path = tempSettingsPath()
            let original = Settings(micActivationMode: mode)

            try SettingsStore.save(original, to: path)
            let loaded = SettingsStore.load(from: path)

            XCTAssertEqual(loaded.micActivationMode, mode)
        }
    }

    func testDefaultsMatchTheSpecsCadenceDefaults() {
        let defaults = Settings.default

        XCTAssertEqual(defaults.glanceIntervalMinSeconds, 120)
        XCTAssertEqual(defaults.glanceIntervalMaxSeconds, 480)
        XCTAssertEqual(defaults.cooldownDurationSeconds, 600)
        XCTAssertEqual(defaults.micActivationMode, .doubleTapFn)
    }

    /// Code-review finding: a hand-edited (or otherwise valid-JSON but
    /// nonsensical) settings file with a non-positive `cooldownDurationSeconds`
    /// must not be accepted as-is -- `JudgeLoop.set_cooldown_duration_seconds`
    /// combined with `in_cooldown` would make Cooldown a permanent no-op
    /// (`cooldown_until = started_at + 0 <= started_at`), so the Brain
    /// would speak on every single glance with no cooldown enforcement at
    /// all. `load` should fall back to the default for that one field.
    func testLoadingANonPositiveCooldownDurationFallsBackToTheDefault() throws {
        let path = tempSettingsPath()
        let corrupted = """
        {"glanceIntervalMinSeconds":120,"glanceIntervalMaxSeconds":480,"cooldownDurationSeconds":0,"micActivationMode":"doubleTapFn"}
        """
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(corrupted.utf8).write(to: URL(fileURLWithPath: path))

        let settings = SettingsStore.load(from: path)

        XCTAssertEqual(settings.cooldownDurationSeconds, Settings.defaultCooldownDurationSeconds)
    }

    /// Same code-review finding: a swapped glance-interval range (min >
    /// max) would otherwise crash `Double.random(in:)` downstream in
    /// `kibitz-glance-loop`'s `GlanceScheduler` -- `load` should normalize
    /// it (swap back into order) rather than pass it through.
    func testLoadingASwappedGlanceIntervalRangeIsNormalized() throws {
        let path = tempSettingsPath()
        let corrupted = """
        {"glanceIntervalMinSeconds":480,"glanceIntervalMaxSeconds":120,"cooldownDurationSeconds":600,"micActivationMode":"doubleTapFn"}
        """
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(corrupted.utf8).write(to: URL(fileURLWithPath: path))

        let settings = SettingsStore.load(from: path)

        XCTAssertLessThanOrEqual(settings.glanceIntervalMinSeconds, settings.glanceIntervalMaxSeconds)
        XCTAssertEqual(settings.glanceIntervalMinSeconds, 120)
        XCTAssertEqual(settings.glanceIntervalMaxSeconds, 480)
    }

    func testSavingCreatesTheParentDirectoryIfNeeded() throws {
        let path = tempSettingsPath() // parent dir deliberately not created yet

        try SettingsStore.save(Settings.default, to: path)

        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }
}
