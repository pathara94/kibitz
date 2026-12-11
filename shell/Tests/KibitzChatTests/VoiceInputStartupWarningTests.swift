import Testing

@testable import KibitzChat

@Test func namesWhatIsBrokenAndTheFix() {
    let text = VoiceInputStartupWarning.text
    #expect(text.contains("Voice input"))
    #expect(text.contains("Fn"))
    #expect(text.contains("Accessibility"))
    #expect(text.contains("System Settings"))
    #expect(text.contains("relaunch"))
}
