/// Builds the `user_reply` NDJSON-ready message (per
/// `docs/design/ipc-protocol.md`) carrying a final speech transcript back to
/// the Brain, in the `[String: Any]` shape `KibitzIPC.NDJSONConnection.send`
/// expects. Pure — no socket I/O here.
public enum UserReplyMessage {
    public static func build(transcript: String) -> [String: Any] {
        return [
            "type": "user_reply",
            "transcript": transcript,
        ]
    }
}
