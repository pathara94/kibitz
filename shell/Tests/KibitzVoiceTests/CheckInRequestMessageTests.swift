import Foundation
import Testing

@testable import KibitzVoice

@Test func buildProducesACheckInRequestMessageWithRoundTrippingBase64Image() {
    let imageData = Data([0x01, 0x02, 0x03])

    let message = CheckInRequestMessage.build(imageData: imageData)

    #expect(message["type"] as? String == "check_in_request")
    let base64 = message["image_base64"] as? String
    #expect(base64 != nil)
    #expect(Data(base64Encoded: base64!) == imageData)
}
