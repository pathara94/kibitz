import Foundation

/// Builds the `check_in_request` NDJSON-ready message (per
/// `docs/design/ipc-protocol.md`, ticket #19) -- sent when a double-tap/
/// long-press Fn listening session ends with no speech captured at all, an
/// on-demand "check in on me" button press requiring no transcript. Pure --
/// no socket I/O here. Carries only a fresh screenshot, unlike
/// `VoiceQueryMessage` (which also carries a transcript).
public enum CheckInRequestMessage {
    public static func build(imageData: Data) -> [String: Any] {
        [
            "type": "check_in_request",
            "image_base64": imageData.base64EncodedString(),
        ]
    }
}
