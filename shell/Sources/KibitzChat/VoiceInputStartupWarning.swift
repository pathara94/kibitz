/// Ticket #27: the fixed text shown, once, in the chat bubble when
/// `FnKeyEventTap` couldn't be started at launch -- most commonly because
/// Accessibility permission hasn't been granted to the (ad-hoc-signed,
/// resigned-on-every-rebuild per #20) `kibitz` binary, but covers any
/// other `FnKeyEventTap.start` failure too, since the fix is the same
/// either way. Before this ticket, the only sign of this was a `print`
/// (see `AppDelegate.setUpVoiceInput`) nobody watches during real use --
/// this is what makes the failure visible in the UI instead. Pure: just
/// the text, no AppKit/NSPanel code here -- see `ChatBubblePanel` for the
/// thin, untested glue that renders it.
public enum VoiceInputStartupWarning {
    public static let text = """
    Voice input (double-tap/long-press Fn) is disabled: kibitz couldn't \
    set up Fn-key detection, most likely because Accessibility permission \
    hasn't been granted. Grant it in System Settings -> Privacy & \
    Security -> Accessibility, then relaunch.
    """
}
