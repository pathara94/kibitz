import ApplicationServices
import Foundation
import KibitzVoice

/// Watches `flagsChanged` events system-wide for the Fn key (ticket #10),
/// routing each transition to a `MicActivationController`. The
/// three-now-merged executables' original versions of this each kept the
/// controller in a top-level script-mode `let` so the C-compatible
/// callback (which can't capture Swift context) could still reach it;
/// `AppDelegate` is a real instance now, so this instead threads the
/// controller through `CGEvent.tapCreate`'s `userInfo`/`refcon` parameter
/// via `Unmanaged`, the standard way a C callback API is given Swift
/// context.
///
/// Thin, untested OS/hardware glue (real `CGEventTap`), consistent with
/// kibitz-v0-spec.md's Shell seam and this project's precedent.
/// Fn's virtual keycode, per kibitz-v0-spec.md's Mic activation decision.
/// File-scope (not a member of `FnKeyEventTap`) so the free-function
/// callback below -- which can't access a type's `private` members from
/// outside the type -- can read it too.
private let fnKeyCode: Int64 = 63

@MainActor
final class FnKeyEventTap {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Creates and enables the tap, routing every Fn `flagsChanged` event
    /// to `controller` for as long as this `FnKeyEventTap` is alive.
    /// Returns `nil` (rather than throwing) if the tap couldn't be created
    /// -- most commonly a missing Accessibility permission -- so the
    /// caller can decide how to report that, mirroring `Client.connectWithRetry`'s
    /// "fail by returning nil" shape elsewhere in this codebase.
    @discardableResult
    func start(controller: MicActivationController) -> Bool {
        let refcon = Unmanaged.passUnretained(controller).toOpaque()
        let eventMask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)

        guard let eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: fnKeyEventTapCallback,
            userInfo: refcon
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: eventTap, enable: true)

        self.eventTap = eventTap
        self.runLoopSource = source
        return true
    }
}

/// Converts one `flagsChanged` `CGEvent` for the Fn key into a `KeyEvent`
/// and routes it to the `MicActivationController` passed through
/// `refcon` by `FnKeyEventTap.start`. A free function, not a closure,
/// since `CGEventTapCallBack` is a C function pointer type and can't
/// capture context directly.
private func fnKeyEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .flagsChanged, let refcon {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if keyCode == fnKeyCode {
            let isFnDown = event.flags.contains(.maskSecondaryFn)
            let timestamp = TimeInterval(event.timestamp) / 1_000_000_000 // ns -> s
            let keyEvent = KeyEvent(isFnDown ? .down : .up, at: timestamp)
            let controller = Unmanaged<MicActivationController>.fromOpaque(refcon).takeUnretainedValue()
            controller.handleFnKeyEvent(keyEvent)
        }
    }
    return Unmanaged.passRetained(event)
}
