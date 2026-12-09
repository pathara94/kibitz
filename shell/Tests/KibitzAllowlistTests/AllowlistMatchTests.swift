import Testing

@testable import KibitzAllowlist

@Test func anAllowlistedAppBundleIDIsAllowed() {
    let allowlist = [AllowlistEntry.app(bundleID: "com.microsoft.VSCode")]

    let decision = AllowlistMatch.evaluate(focus: .app(bundleID: "com.microsoft.VSCode"), allowlist: allowlist)

    #expect(decision == .allowed)
}

@Test func aDifferentSiteInTheSameBrowserIsBlocked() {
    let allowlist = [AllowlistEntry.site(browser: "chrome", domain: "leetcode.com", pathPrefix: nil)]

    let decision = AllowlistMatch.evaluate(
        focus: .site(browser: "chrome", url: "https://mail.google.com/mail/u/0/"),
        allowlist: allowlist
    )

    #expect(decision == .blocked)
}

@Test func anAppNotOnTheAllowlistIsBlocked() {
    let allowlist = [AllowlistEntry.app(bundleID: "com.microsoft.VSCode")]

    let decision = AllowlistMatch.evaluate(focus: .app(bundleID: "com.apple.mail"), allowlist: allowlist)

    #expect(decision == .blocked)
}

@Test func aURLMatchingTheConfiguredPathPrefixIsAllowed() {
    let allowlist = [
        AllowlistEntry.site(
            browser: "chrome",
            domain: "claude.ai",
            pathPrefix: "/project/interview-prep-abc123"
        )
    ]

    let decision = AllowlistMatch.evaluate(
        focus: .site(browser: "chrome", url: "https://claude.ai/project/interview-prep-abc123/chat/xyz"),
        allowlist: allowlist
    )

    #expect(decision == .allowed)
}

@Test func aURLOnTheSameDomainButOutsideTheConfiguredPathPrefixIsBlocked() {
    let allowlist = [
        AllowlistEntry.site(
            browser: "chrome",
            domain: "claude.ai",
            pathPrefix: "/project/interview-prep-abc123"
        )
    ]

    let decision = AllowlistMatch.evaluate(
        focus: .site(browser: "chrome", url: "https://claude.ai/project/unrelated-project/chat/xyz"),
        allowlist: allowlist
    )

    #expect(decision == .blocked)
}

@Test func aURLWhoseCharactersMerelyStartWithThePathPrefixStringIsBlocked() {
    // "/project/interview-prep-abc1234-unrelated" shares every character of the
    // prefix "/project/interview-prep-abc123" but is a different, sibling path —
    // the match must respect path-segment boundaries, not raw string prefixing.
    let allowlist = [
        AllowlistEntry.site(
            browser: "chrome",
            domain: "claude.ai",
            pathPrefix: "/project/interview-prep-abc123"
        )
    ]

    let decision = AllowlistMatch.evaluate(
        focus: .site(browser: "chrome", url: "https://claude.ai/project/interview-prep-abc1234-unrelated/chat/xyz"),
        allowlist: allowlist
    )

    #expect(decision == .blocked)
}

@Test func aSiteOnTheAllowlistByDomainIsAllowed() {
    let allowlist = [AllowlistEntry.site(browser: "chrome", domain: "leetcode.com", pathPrefix: nil)]

    let decision = AllowlistMatch.evaluate(
        focus: .site(browser: "chrome", url: "https://leetcode.com/problems/two-sum/"),
        allowlist: allowlist
    )

    #expect(decision == .allowed)
}

@Test func domainMatchingIsCaseInsensitive() {
    let allowlist = [AllowlistEntry.site(browser: "chrome", domain: "leetcode.com", pathPrefix: nil)]

    let decision = AllowlistMatch.evaluate(
        focus: .site(browser: "chrome", url: "https://LeetCode.com/problems/two-sum/"),
        allowlist: allowlist
    )

    #expect(decision == .allowed)
}
