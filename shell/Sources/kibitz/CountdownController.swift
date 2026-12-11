import Foundation
import KibitzChat
import KibitzSettings

/// Drives the visible countdown label beside the floating icon (ticket
/// #28): "Glance in N sec" while waiting for the next ambient glance, or
/// "Cooldown for N sec" instead while Cooldown is active -- the two are
/// mutually exclusive, so one label covers both. Hidden entirely while the
/// icon is blocked. Ticks once per second; thin, untested OS/`Timer` glue
/// around the pure `CountdownDisplay` (KibitzChat) formatting.
@MainActor
final class CountdownController {
    private let labelPanel: CountdownLabelPanel
    private let glanceScheduler: GlanceScheduler
    private let isAllowedProvider: () -> Bool
    private var tickTimer: Timer?

    /// When the currently-active Cooldown began -- `nil` means no
    /// Cooldown is active.
    private var cooldownStartedAt: Date?

    /// The duration currently in effect for the active Cooldown -- seeded
    /// from `cooldown_started`'s own `duration_seconds` (the value the
    /// Brain is *actually* using for this Cooldown, which code review
    /// pointed out could in principle differ from the Shell's own
    /// `sharedSettings.current` at that exact instant, e.g. around a
    /// reconnect), then kept live afterward by subscribing to
    /// `sharedSettings` so a Settings change made mid-Cooldown still
    /// updates it immediately -- without assuming the Shell's current
    /// value already matches what the Brain started with.
    private var cooldownDuration: Double?

    init(
        labelPanel: CountdownLabelPanel,
        glanceScheduler: GlanceScheduler,
        sharedSettings: SharedSettings,
        isAllowedProvider: @escaping () -> Bool
    ) {
        self.labelPanel = labelPanel
        self.glanceScheduler = glanceScheduler
        self.isAllowedProvider = isAllowedProvider

        sharedSettings.subscribe { [weak self] newSettings in
            // Only matters while a Cooldown is actually active -- there's
            // nothing to keep live otherwise, and `cooldownDuration` stays
            // `nil` until the next `cooldown_started` seeds it afresh.
            guard self?.cooldownStartedAt != nil else { return }
            self?.cooldownDuration = newSettings.cooldownDurationSeconds
        }
    }

    func start() {
        tick()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    /// Handles a `cooldown_started`/`cooldown_ended` message (ticket #28),
    /// decided upstream by `CooldownStatusContent` and routed here by
    /// `ReplyListener`.
    func handle(_ status: CooldownStatusMessage) {
        switch status {
        case .started(let durationSeconds):
            cooldownStartedAt = Date()
            cooldownDuration = durationSeconds
        case .ended:
            cooldownStartedAt = nil
            cooldownDuration = nil
        }
        tick() // reflect the change immediately, not on the next full second
    }

    private func tick() {
        guard isAllowedProvider() else {
            labelPanel.hide()
            return
        }

        if let cooldownStartedAt, let cooldownDuration {
            let elapsed = Date().timeIntervalSince(cooldownStartedAt)
            let remaining = cooldownDuration - elapsed
            if remaining > 0 {
                labelPanel.show(CountdownDisplay.cooldownText(secondsRemaining: Int(ceil(remaining))))
                return
            }
            // Naturally expired -- the Brain never sends a message for
            // this case (see cooldown_ended's own doc comment); this is
            // the Shell noticing it on its own.
            self.cooldownStartedAt = nil
            self.cooldownDuration = nil
        }

        if let secondsUntilNextGlance = glanceScheduler.secondsUntilNextGlance {
            labelPanel.show(CountdownDisplay.glanceText(secondsRemaining: secondsUntilNextGlance))
        } else {
            labelPanel.hide()
        }
    }
}
