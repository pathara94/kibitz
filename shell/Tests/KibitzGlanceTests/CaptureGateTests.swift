import Testing

import KibitzAllowlist
@testable import KibitzGlance

@Test func anAllowedDecisionShouldCapture() {
    #expect(CaptureGate.shouldCapture(for: .allowed) == true)
}

@Test func aBlockedDecisionShouldNotCapture() {
    #expect(CaptureGate.shouldCapture(for: .blocked) == false)
}
