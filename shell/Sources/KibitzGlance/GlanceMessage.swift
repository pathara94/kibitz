import Foundation

import KibitzAllowlist

/// Builds the `glance` NDJSON message (see docs/design/ipc-protocol.md) sent
/// to the Brain once the capture gate has allowed and a screenshot has been
/// taken. NDJSON is one JSON object per line of text, so the raw image
/// bytes can't go over the wire unencoded — they're base64-encoded inline
/// under `image_base64` rather than sent as a separate binary frame, which
/// keeps the existing one-line-per-message framing from ticket #2 instead
/// of inventing a second transport mode, at the cost of ~33% size overhead
/// versus raw bytes (acceptable for v0's one local screenshot per Glance).
public enum GlanceMessage {
    public static func build(focus: Focus, imageData: Data) -> [String: Any] {
        [
            "type": "glance",
            "identity": identity(for: focus),
            "image_base64": imageData.base64EncodedString(),
        ]
    }

    private static func identity(for focus: Focus) -> [String: Any] {
        switch focus {
        case .app(let bundleID):
            return ["kind": "app", "bundle_id": bundleID]
        case .site(let browser, let url):
            return ["kind": "site", "browser": browser, "url": url]
        }
    }
}
