import XCTest

@testable import KibitzChat

/// Seam 3 (ticket #8): a pure type/function deciding chat-bubble display
/// content from an incoming `speak` message dict, and — the ticket's "only
/// one message at a time; no backlog" acceptance criterion — *replacing*
/// whatever was being shown rather than queuing. The real floating NSPanel
/// rendering is thin, untested glue layered on top of this seam (see
/// kibitz-glance-loop/main.swift), consistent with this project's precedent.
final class ChatBubbleStateTests: XCTestCase {
    func testDecidesASpeakMessageIntoItsOutcomeAndText() {
        let message: [String: Any] = ["type": "speak", "outcome": "advice", "text": "try memoizing this"]

        let decided = ChatBubbleContent.decide(from: message)

        XCTAssertEqual(decided, ChatBubbleMessage(outcome: "advice", text: "try memoizing this"))
    }

    func testIgnoresAPongMessage() {
        let message: [String: Any] = ["type": "pong"]

        XCTAssertNil(ChatBubbleContent.decide(from: message))
    }

    func testIgnoresASpeakMessageMissingText() {
        let message: [String: Any] = ["type": "speak", "outcome": "advice"]

        XCTAssertNil(ChatBubbleContent.decide(from: message))
    }

    func testApplyingASpeakMessageShowsIt() {
        let state = ChatBubbleState()

        state.apply(["type": "speak", "outcome": "question", "text": "what's the time complexity?"])

        XCTAssertEqual(state.currentMessage, ChatBubbleMessage(outcome: "question", text: "what's the time complexity?"))
    }

    func testASecondSpeakMessageReplacesTheFirstRatherThanQueuing() {
        let state = ChatBubbleState()

        state.apply(["type": "speak", "outcome": "advice", "text": "first message"])
        state.apply(["type": "speak", "outcome": "question", "text": "second message"])

        // Only one message is ever current -- no backlog of multiple
        // outcomes piling up, per the ticket's acceptance criteria.
        XCTAssertEqual(state.currentMessage, ChatBubbleMessage(outcome: "question", text: "second message"))
    }

    func testANonSpeakMessageLeavesTheCurrentlyShownMessageUntouched() {
        let state = ChatBubbleState()
        state.apply(["type": "speak", "outcome": "advice", "text": "still showing this"])

        state.apply(["type": "provider_status", "status": "unreachable"])

        XCTAssertEqual(state.currentMessage, ChatBubbleMessage(outcome: "advice", text: "still showing this"))
    }

    /// `apply`'s return value distinguishes "this message updated the
    /// display" from "nothing is currently shown" -- a caller (e.g.
    /// `kibitz-glance-loop`'s reply listener) relies on `nil` here meaning
    /// "don't re-render," without needing to call `ChatBubbleContent.decide`
    /// a second time itself just to find that out.
    func testApplyReturnsTheDecidedMessageWhenItUpdatesTheDisplay() {
        let state = ChatBubbleState()

        let result = state.apply(["type": "speak", "outcome": "advice", "text": "hello"])

        XCTAssertEqual(result, ChatBubbleMessage(outcome: "advice", text: "hello"))
    }

    func testApplyReturnsNilForANonSpeakMessageEvenWhileAMessageIsAlreadyShown() {
        let state = ChatBubbleState()
        state.apply(["type": "speak", "outcome": "advice", "text": "still showing this"])

        let result = state.apply(["type": "provider_status", "status": "unreachable"])

        XCTAssertNil(result)
    }
}
