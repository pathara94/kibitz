import XCTest

@testable import KibitzChat

/// Ticket #9 (TTS playback): a pure seam deciding what text to speak aloud
/// from the same decided `ChatBubbleMessage` that `ChatBubbleState.apply`
/// already hands to the chat-bubble display. Pinning this as a named
/// function -- rather than inlining `message.text` at both the display call
/// site and the speech call site -- makes "the spoken audio and the
/// chat-bubble text match" (per the ticket's acceptance criteria) a real
/// assertion about one shared source, not just a reading of two call sites
/// that happen to agree today.
final class SpeechUtteranceTests: XCTestCase {
    func testSpeaksExactlyTheChatBubbleMessagesText() {
        let message = ChatBubbleMessage(outcome: "advice", text: "try memoizing this")

        let utteranceText = SpeechUtteranceContent.decide(from: message)

        XCTAssertEqual(utteranceText, "try memoizing this")
    }

    func testSpeaksTheFullTextOfADifferentMessageUnchanged() {
        let message = ChatBubbleMessage(outcome: "question", text: "what's the time complexity?")

        let utteranceText = SpeechUtteranceContent.decide(from: message)

        XCTAssertEqual(utteranceText, "what's the time complexity?")
    }
}
