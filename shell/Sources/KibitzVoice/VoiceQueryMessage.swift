import Foundation

/// Builds the `voice_query` NDJSON-ready message (per
/// `docs/design/ipc-protocol.md`, ticket #26) carrying a deliberate voice
/// reply's final transcript *and* a screenshot captured fresh at reply-time
/// back to the Brain, in the `[String: Any]` shape
/// `KibitzIPC.NDJSONConnection.send` expects. Pure — no socket I/O here.
/// Mirrors `KibitzGlance.GlanceMessage`'s base64-inline-image approach
/// (NDJSON is one JSON object per line, so raw bytes can't travel
/// unencoded) and `UserReplyMessage`'s transcript field — this message
/// carries both, atomically, rather than requiring the Brain to correlate
/// two separate messages by arrival order.
public enum VoiceQueryMessage {
    public static func build(transcript: String, imageData: Data) -> [String: Any] {
        [
            "type": "voice_query",
            "transcript": transcript,
            "image_base64": imageData.base64EncodedString(),
        ]
    }
}
