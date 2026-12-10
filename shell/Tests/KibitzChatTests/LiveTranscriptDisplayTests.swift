import Testing

@testable import KibitzChat

@Test func prefixesTheTranscriptToDistinguishItFromKibitzsOwnWords() {
    #expect(LiveTranscriptDisplay.text(for: "what should I do here") == "You: what should I do here")
}

@Test func handlesAnEmptyTranscript() {
    #expect(LiveTranscriptDisplay.text(for: "") == "You: ")
}
