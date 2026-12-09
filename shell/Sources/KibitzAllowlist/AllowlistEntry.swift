/// One entry in the human-edited allowlist YAML: either a whole native app
/// (matched by bundle ID) or a specific browser site (matched by domain,
/// optionally scoped to a path prefix).
public enum AllowlistEntry: Equatable {
    case app(bundleID: String)
    case site(browser: String, domain: String, pathPrefix: String?)
}
