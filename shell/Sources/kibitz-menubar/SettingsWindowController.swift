import AppKit
import KibitzSettings

/// The settings panel (ticket #13), reachable from the floating icon's
/// menu via "Settings…" (see `MenuBarController`). Lets the user tune the
/// glance-interval bounds, cooldown duration, and mic-activation mode.
///
/// Every control writes through `SettingsStore` to the shared
/// `~/.kibitz/settings.json` immediately on change (on end-of-editing for
/// the two numeric fields, on click for the mic-activation segmented
/// control) -- that write-through is the whole cross-process propagation
/// mechanism (see this ticket's report): `kibitz-glance-loop` and
/// `kibitz-voice-input` each poll the same file on their own short timers
/// and pick the new value up without this window, or either of those
/// other two processes, needing to restart.
///
/// Thin AppKit glue around `KibitzSettings`'s tested `Settings`/
/// `SettingsStore` seam -- real `NSWindow`/`NSTextField`/`NSSegmentedControl`
/// interaction isn't unit-tested, consistent with this project's Shell-seam
/// precedent (kibitz-v0-spec.md: "Real ... are treated as thin, untested
/// OS glue").
@MainActor
final class SettingsWindowController: NSWindowController, NSTextFieldDelegate {
    private let settingsPath: String
    private var settings: Settings

    private let minIntervalField = NSTextField()
    private let maxIntervalField = NSTextField()
    private let cooldownField = NSTextField()
    private let micModeControl = NSSegmentedControl()

    init(settingsPath: String = SettingsStore.defaultPath) {
        self.settingsPath = settingsPath
        self.settings = SettingsStore.load(from: settingsPath)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 230),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "kibitz Settings"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        buildUI()
        applySettingsToControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController does not support NSCoder")
    }

    /// Re-reads the settings file (in case another process -- or this
    /// window, left open from before -- wrote a change) and shows the
    /// window, bringing it and the app to the front.
    func show() {
        settings = SettingsStore.load(from: settingsPath)
        applySettingsToControls()
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - UI construction

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        minIntervalField.delegate = self
        maxIntervalField.delegate = self
        cooldownField.delegate = self

        micModeControl.segmentCount = 3
        micModeControl.setLabel("Double-tap Fn", forSegment: 0)
        micModeControl.setLabel("Long-press Fn", forSegment: 1)
        micModeControl.setLabel("Live mic", forSegment: 2)
        micModeControl.segmentStyle = .automatic
        micModeControl.target = self
        micModeControl.action = #selector(micModeChanged)

        let stack = NSStackView(views: [
            fieldRow(label: "Glance interval min (s):", field: minIntervalField),
            fieldRow(label: "Glance interval max (s):", field: maxIntervalField),
            fieldRow(label: "Cooldown duration (s):", field: cooldownField),
            labeledRow(label: "Mic activation:", control: micModeControl),
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -20),
        ])
    }

    private func fieldRow(label text: String, field: NSTextField) -> NSView {
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 80).isActive = true
        return labeledRow(label: text, control: field)
    }

    private func labeledRow(label text: String, control: NSView) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    // MARK: - Settings <-> controls

    private func applySettingsToControls() {
        minIntervalField.stringValue = String(format: "%.0f", settings.glanceIntervalMinSeconds)
        maxIntervalField.stringValue = String(format: "%.0f", settings.glanceIntervalMaxSeconds)
        cooldownField.stringValue = String(format: "%.0f", settings.cooldownDurationSeconds)
        micModeControl.selectedSegment = Self.segmentIndex(for: settings.micActivationMode)
    }

    private static func segmentIndex(for mode: MicActivationMode) -> Int {
        switch mode {
        case .doubleTapFn: return 0
        case .longPressFn: return 1
        case .liveMic: return 2
        }
    }

    private static func mode(forSegment index: Int) -> MicActivationMode {
        switch index {
        case 0: return .doubleTapFn
        case 1: return .longPressFn
        case 2: return .liveMic
        default: return .doubleTapFn
        }
    }

    /// Writes `settings` through `SettingsStore` immediately -- the
    /// mechanism other processes pick up (see file header).
    private func persist() {
        do {
            try SettingsStore.save(settings, to: settingsPath)
            print("kibitz-menubar: saved settings to \(settingsPath)")
        } catch {
            print("kibitz-menubar: failed to save settings: \(error)")
        }
    }

    @objc private func micModeChanged(_ sender: NSSegmentedControl) {
        settings.micActivationMode = Self.mode(forSegment: sender.selectedSegment)
        persist()
    }

    /// Fires when a text field ends editing (Return key, or losing focus
    /// to another control/window) -- deliberately not on every keystroke,
    /// so an in-progress, possibly-invalid partial number is never
    /// persisted. Non-positive or unparseable input is ignored, leaving
    /// the field's current committed `settings` value in place, rather
    /// than persisting a nonsensical interval/cooldown.
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }

        if field === minIntervalField {
            let value = minIntervalField.doubleValue
            guard value > 0 else { applySettingsToControls(); return }
            settings.glanceIntervalMinSeconds = value
        } else if field === maxIntervalField {
            let value = maxIntervalField.doubleValue
            guard value > 0 else { applySettingsToControls(); return }
            settings.glanceIntervalMaxSeconds = value
        } else if field === cooldownField {
            let value = cooldownField.doubleValue
            guard value > 0 else { applySettingsToControls(); return }
            settings.cooldownDurationSeconds = value
        } else {
            return
        }
        persist()
    }
}
