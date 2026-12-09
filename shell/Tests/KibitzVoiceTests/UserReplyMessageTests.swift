import Testing

@testable import KibitzVoice

@Test func buildProducesAUserReplyMessageCarryingTheFinalTranscript() {
    let message = UserReplyMessage.build(transcript: "what time is it")

    #expect(message["type"] as? String == "user_reply")
    #expect(message["transcript"] as? String == "what time is it")
}
