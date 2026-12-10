import Foundation
import Testing

@testable import KibitzVoice

@Test func buildProducesAVoiceQueryMessageCarryingTheTranscriptAndRoundTrippingBase64Image() {
    let imageData = Data([0xDE, 0xAD, 0xBE, 0xEF])

    let message = VoiceQueryMessage.build(transcript: "what should I do here?", imageData: imageData)

    #expect(message["type"] as? String == "voice_query")
    #expect(message["transcript"] as? String == "what should I do here?")

    let base64 = message["image_base64"] as? String
    #expect(base64 != nil)
    #expect(Data(base64Encoded: base64!) == imageData)
}
