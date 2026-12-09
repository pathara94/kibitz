import Testing

@testable import KibitzAllowlist

@Test func parsesAnAppEntry() throws {
    let yaml = """
    - type: app
      bundle_id: com.microsoft.VSCode
    """

    let entries = try AllowlistParser.parse(yaml)

    #expect(entries == [.app(bundleID: "com.microsoft.VSCode")])
}

@Test func parsesASiteEntryWithoutAPathPrefix() throws {
    let yaml = """
    - type: site
      browser: chrome
      domain: leetcode.com
    """

    let entries = try AllowlistParser.parse(yaml)

    #expect(entries == [.site(browser: "chrome", domain: "leetcode.com", pathPrefix: nil)])
}

@Test func parsesASiteEntryWithAPathPrefix() throws {
    let yaml = """
    - type: site
      browser: chrome
      domain: claude.ai
      path_prefix: /project/interview-prep-abc123
    """

    let entries = try AllowlistParser.parse(yaml)

    #expect(entries == [
        .site(browser: "chrome", domain: "claude.ai", pathPrefix: "/project/interview-prep-abc123")
    ])
}

@Test func parsesMultipleEntriesInOneList() throws {
    let yaml = """
    - type: app
      bundle_id: com.microsoft.VSCode
    - type: site
      browser: chrome
      domain: leetcode.com
    - type: site
      browser: chrome
      domain: claude.ai
      path_prefix: /project/interview-prep-abc123
    """

    let entries = try AllowlistParser.parse(yaml)

    #expect(entries == [
        .app(bundleID: "com.microsoft.VSCode"),
        .site(browser: "chrome", domain: "leetcode.com", pathPrefix: nil),
        .site(browser: "chrome", domain: "claude.ai", pathPrefix: "/project/interview-prep-abc123"),
    ])
}
