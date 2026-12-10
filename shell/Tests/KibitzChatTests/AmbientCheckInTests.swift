import XCTest

@testable import KibitzChat

/// Ticket #19's seam: deciding whether an incoming message is an
/// `ambient_check_in`, kept deliberately separate from `ChatBubbleContent`/
/// `ChatBubbleState` -- see `AmbientCheckIn.swift`'s doc comment.
final class AmbientCheckInTests: XCTestCase {
    func testDecidesAnAmbientCheckInMessageIntoItsText() {
        let message: [String: Any] = ["type": "ambient_check_in", "text": "keep going"]

        let decided = AmbientCheckInContent.decide(from: message)

        XCTAssertEqual(decided, AmbientCheckInMessage(text: "keep going"))
    }

    func testIgnoresASpeakMessage() {
        let message: [String: Any] = ["type": "speak", "outcome": "advice", "text": "try memoizing this"]

        XCTAssertNil(AmbientCheckInContent.decide(from: message))
    }

    func testIgnoresAnAmbientCheckInMessageMissingText() {
        let message: [String: Any] = ["type": "ambient_check_in"]

        XCTAssertNil(AmbientCheckInContent.decide(from: message))
    }

    func testIgnoresAPongMessage() {
        let message: [String: Any] = ["type": "pong"]

        XCTAssertNil(AmbientCheckInContent.decide(from: message))
    }
}
