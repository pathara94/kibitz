import Testing

@testable import KibitzVoice

@Test func twoTapsWithinMaxGapCompleteADoubleTapOnTheSecondKeyDown() {
    var detector = DoubleTapDetector(maxGap: 0.3)

    #expect(detector.handle(KeyEvent(.down, at: 0.0)) == false)
    #expect(detector.handle(KeyEvent(.up, at: 0.05)) == false)
    // Second tap's key-down arrives 0.10s after the first tap's key-up,
    // well within the 0.3s max gap: this is the event that completes it.
    #expect(detector.handle(KeyEvent(.down, at: 0.15)) == true)
}

@Test func aSingleTapWithNoSecondTapNeverCompletes() {
    var detector = DoubleTapDetector(maxGap: 0.3)

    #expect(detector.handle(KeyEvent(.down, at: 0.0)) == false)
    #expect(detector.handle(KeyEvent(.up, at: 0.05)) == false)
}

@Test func twoTapsFartherApartThanMaxGapDoNotCompleteADoubleTap() {
    var detector = DoubleTapDetector(maxGap: 0.3)

    #expect(detector.handle(KeyEvent(.down, at: 0.0)) == false)
    #expect(detector.handle(KeyEvent(.up, at: 0.05)) == false)
    // 0.95s after the first tap's key-up: well outside the 0.3s max gap.
    #expect(detector.handle(KeyEvent(.down, at: 1.0)) == false)
    #expect(detector.handle(KeyEvent(.up, at: 1.05)) == false)
}

@Test func aGapExactlyAtTheMaxGapThresholdStillCompletesADoubleTap() {
    var detector = DoubleTapDetector(maxGap: 0.3)

    #expect(detector.handle(KeyEvent(.down, at: 0.0)) == false)
    #expect(detector.handle(KeyEvent(.up, at: 0.1)) == false)
    // Exactly 0.3s after the first tap's key-up: the threshold is inclusive.
    #expect(detector.handle(KeyEvent(.down, at: 0.4)) == true)
}

@Test func aGapJustOverTheMaxGapThresholdDoesNotCompleteADoubleTap() {
    var detector = DoubleTapDetector(maxGap: 0.3)

    #expect(detector.handle(KeyEvent(.down, at: 0.0)) == false)
    #expect(detector.handle(KeyEvent(.up, at: 0.1)) == false)
    #expect(detector.handle(KeyEvent(.down, at: 0.400001)) == false)
}
