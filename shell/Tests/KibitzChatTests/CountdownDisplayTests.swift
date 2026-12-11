import Testing

@testable import KibitzChat

@Test func formatsTheGlanceCountdownPhrase() {
    #expect(CountdownDisplay.glanceText(secondsRemaining: 15) == "Glance in 15 sec")
}

@Test func formatsTheCooldownCountdownPhrase() {
    #expect(CountdownDisplay.cooldownText(secondsRemaining: 45) == "Cooldown for 45 sec")
}

@Test func clampsAGlanceCountdownBelowZeroToZero() {
    #expect(CountdownDisplay.glanceText(secondsRemaining: -3) == "Glance in 0 sec")
}

@Test func clampsACooldownCountdownBelowZeroToZero() {
    #expect(CountdownDisplay.cooldownText(secondsRemaining: -1) == "Cooldown for 0 sec")
}
