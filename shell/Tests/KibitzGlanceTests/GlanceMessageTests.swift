import Foundation
import Testing

import KibitzAllowlist
@testable import KibitzGlance

@Test func buildsAGlanceMessageForAnAppFocusWithRoundTrippingBase64Image() {
    let imageData = Data([0xDE, 0xAD, 0xBE, 0xEF])

    let message = GlanceMessage.build(focus: .app(bundleID: "com.microsoft.VSCode"), imageData: imageData)

    #expect(message["type"] as? String == "glance")
    let identity = message["identity"] as? [String: Any]
    #expect(identity?["kind"] as? String == "app")
    #expect(identity?["bundle_id"] as? String == "com.microsoft.VSCode")

    let base64 = message["image_base64"] as? String
    #expect(base64 != nil)
    #expect(Data(base64Encoded: base64!) == imageData)
}

@Test func buildsAGlanceMessageForASiteFocusWithRoundTrippingBase64Image() {
    let imageData = Data([0x01, 0x02, 0x03, 0x04, 0x05])

    let message = GlanceMessage.build(
        focus: .site(browser: "chrome", url: "https://leetcode.com/problems/two-sum/"),
        imageData: imageData
    )

    #expect(message["type"] as? String == "glance")
    let identity = message["identity"] as? [String: Any]
    #expect(identity?["kind"] as? String == "site")
    #expect(identity?["browser"] as? String == "chrome")
    #expect(identity?["url"] as? String == "https://leetcode.com/problems/two-sum/")

    let base64 = message["image_base64"] as? String
    #expect(base64 != nil)
    #expect(Data(base64Encoded: base64!) == imageData)
}
