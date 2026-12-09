import Testing

@testable import KibitzAllowlist

@Test func anAllowedAppShowsItsBundleIDAsTheIdentityLabel() {
    let state = IconState.from(decision: .allowed, focus: .app(bundleID: "com.microsoft.VSCode"))

    #expect(state == .allowed(identityLabel: "com.microsoft.VSCode"))
}

@Test func anAllowedBareDomainSiteShowsJustTheDomainAsTheIdentityLabel() {
    let state = IconState.from(
        decision: .allowed,
        focus: .site(browser: "chrome", url: "https://leetcode.com/")
    )

    #expect(state == .allowed(identityLabel: "leetcode.com"))
}

@Test func anAllowedPathScopedSiteIncludesThePathInTheIdentityLabelUnlikeABareDomain() {
    let state = IconState.from(
        decision: .allowed,
        focus: .site(browser: "chrome", url: "https://claude.ai/project/interview-prep-abc123/chat/xyz")
    )

    #expect(state == .allowed(identityLabel: "claude.ai/project/interview-prep-abc123/chat/xyz"))
}

@Test func aBlockedAppYieldsBlockedWithNoIdentityInfo() {
    let state = IconState.from(decision: .blocked, focus: .app(bundleID: "com.apple.mail"))

    #expect(state == .blocked)
}

@Test func aBlockedSiteYieldsBlockedWithNoIdentityInfo() {
    let state = IconState.from(
        decision: .blocked,
        focus: .site(browser: "chrome", url: "https://mail.google.com/mail/u/0/")
    )

    #expect(state == .blocked)
}
