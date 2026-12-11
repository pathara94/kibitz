import Foundation
import KibitzAllowlist
import KibitzFocus
import KibitzGlance
import KibitzIPC
import KibitzSettings

/// Fires on a randomized interval, detects focus, evaluates the allowlist
/// gate, and on `.allowed` captures + sends one `glance` message. The timer
/// keeps firing on its randomized interval regardless of focus state, per
/// kibitz-v0-spec.md's Capture gate bullet -- a non-allowlisted focus just
/// means this cycle captures nothing, not a paused timer.
///
/// Reads `sharedSettings.current` directly rather than polling
/// `~/.kibitz/settings.json` itself (ticket #16): since the Settings panel,
/// this scheduler, and the mic-activation controller are all one process
/// now, `SharedSettings.update` already keeps `current` live the moment a
/// change is made, with no poll delay to wait out.
@MainActor
final class GlanceScheduler {
    private let connection: NDJSONConnection
    private let allowlist: [AllowlistEntry]
    private let sharedSettings: SharedSettings
    private var timer: Timer?

    /// Detects a changed `cooldown_duration_seconds` across cycles (ticket
    /// #13), so this doesn't send a redundant `settings_update` every
    /// single cycle -- only committed once `sendSettingsUpdateIfChanged`'s
    /// send actually succeeds, so a failed send (Brain unreachable) is
    /// retried on the next cycle rather than given up on.
    private var cooldownDurationChangeDetector = ChangeDetector<Double>()

    /// Ticket #28: when the current timer is due to fire next -- set
    /// every time `scheduleNext()` schedules one, read by
    /// `secondsUntilNextGlance` for the visible countdown label. A plain
    /// `Date`, not injected-clock state like the Brain's `JudgeLoop` uses:
    /// this is real-wall-clock OS/UI glue (consistent with
    /// `FloatingIconController`'s own direct `Date()` use for its
    /// animation timing), not something under test here.
    private var nextFireAt: Date?

    init(connection: NDJSONConnection, allowlist: [AllowlistEntry], sharedSettings: SharedSettings) {
        self.connection = connection
        self.allowlist = allowlist
        self.sharedSettings = sharedSettings
    }

    func start() {
        scheduleNext()
    }

    /// Whole seconds remaining until the next glance timer fires, for
    /// `CountdownController`'s visible "Glance in N sec" label (ticket
    /// #28). `nil` only before `start()` has ever scheduled anything.
    var secondsUntilNextGlance: Int? {
        guard let nextFireAt else { return nil }
        return Int(ceil(nextFireAt.timeIntervalSinceNow))
    }

    private func scheduleNext() {
        // `Settings.sanitized()` (applied by `SettingsStore.load`, which
        // constructed `sharedSettings.current`) always returns sane,
        // min<=max, positive bounds -- `Double.random(in:)` below relies on
        // that guarantee rather than re-deriving it here too.
        let settings = sharedSettings.current
        sendSettingsUpdateIfChanged(settings)

        let interval = Double.random(in: settings.glanceIntervalMinSeconds...settings.glanceIntervalMaxSeconds)
        nextFireAt = Date().addingTimeInterval(interval)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            // Timer's closure isn't statically known to the compiler to run
            // on the main actor (even though it always does here, since
            // this timer is only ever scheduled from `@MainActor` code), so
            // hop through a `Task` rather than calling `fire()` directly.
            Task { @MainActor in
                self?.fire()
            }
        }
    }

    private func sendSettingsUpdateIfChanged(_ settings: Settings) {
        guard cooldownDurationChangeDetector.hasChanged(to: settings.cooldownDurationSeconds) else { return }
        do {
            try connection.send(SettingsUpdateMessage.build(cooldownDurationSeconds: settings.cooldownDurationSeconds))
            cooldownDurationChangeDetector.commit(settings.cooldownDurationSeconds)
            print("kibitz: sent settings_update (cooldown_duration_seconds=\(settings.cooldownDurationSeconds)) to Brain")
        } catch {
            // Per kibitz-v0-spec.md's Cadence defaults bullet: if the
            // Brain is unreachable, the message is dropped silently, no
            // retry/user-facing feedback -- deliberately not committed, so
            // the next cycle tries again naturally rather than giving up
            // on this value forever.
            print("kibitz: failed to send settings_update: \(error)")
        }
    }

    /// Runs one capture+send cycle, then schedules the next one -- the next
    /// `Timer` is deliberately not scheduled until this cycle (including
    /// its `connection.send()` call, if any) has fully finished, so this
    /// scheduler's sends never overlap each other even though each one
    /// involves an `await`.
    private func fire() {
        Task { @MainActor in
            await self.performGlance()
            self.scheduleNext()
        }
    }

    private func performGlance() async {
        guard let (focus, bundleID) = FocusDetection.currentFocusWithBundleID() else { return }
        let decision = AllowlistMatch.evaluate(focus: focus, allowlist: allowlist)
        guard CaptureGate.shouldCapture(for: decision) else { return }

        do {
            let imageData = try await WindowCapture.captureFocusedWindowPNG(bundleID: bundleID)
            let message = GlanceMessage.build(focus: focus, imageData: imageData)
            try connection.send(message)
            print("kibitz: sent glance (\(imageData.count) bytes) to Brain")
        } catch {
            print("kibitz: glance capture/send failed: \(error)")
        }
    }
}
