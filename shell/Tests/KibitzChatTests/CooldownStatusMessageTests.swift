import XCTest

@testable import KibitzChat

final class CooldownStatusMessageTests: XCTestCase {
    func testDecidesACooldownStartedMessageIntoItsDuration() {
        let message: [String: Any] = ["type": "cooldown_started", "duration_seconds": 45.0]

        XCTAssertEqual(CooldownStatusContent.decide(from: message), .started(durationSeconds: 45.0))
    }

    func testDecidesACooldownEndedMessage() {
        let message: [String: Any] = ["type": "cooldown_ended"]

        XCTAssertEqual(CooldownStatusContent.decide(from: message), .ended)
    }

    func testIgnoresACooldownStartedMessageMissingDuration() {
        let message: [String: Any] = ["type": "cooldown_started"]

        XCTAssertNil(CooldownStatusContent.decide(from: message))
    }

    func testIgnoresASpeakMessage() {
        let message: [String: Any] = ["type": "speak", "outcome": "advice", "text": "try memoizing this"]

        XCTAssertNil(CooldownStatusContent.decide(from: message))
    }

    func testIgnoresAPongMessage() {
        let message: [String: Any] = ["type": "pong"]

        XCTAssertNil(CooldownStatusContent.decide(from: message))
    }
}
