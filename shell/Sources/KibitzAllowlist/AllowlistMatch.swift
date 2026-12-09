import Foundation

/// The capture gate's matching predicate: given the current focus and the
/// parsed allowlist, decides allow or deny. Pure — takes already-extracted
/// plain values, never calls NSWorkspace or AppleScript itself.
public enum AllowlistMatch {
    public static func evaluate(focus: Focus, allowlist: [AllowlistEntry]) -> AllowlistDecision {
        switch focus {
        case .app(let bundleID):
            return allowlist.contains { entry in
                if case .app(let allowedBundleID) = entry {
                    return allowedBundleID == bundleID
                }
                return false
            } ? .allowed : .blocked
        case .site(let browser, let url):
            let components = URLComponents(string: url)
            let host = components?.host?.lowercased()
            let path = components?.path ?? ""
            return allowlist.contains { entry in
                guard case .site(let allowedBrowser, let domain, let pathPrefix) = entry else {
                    return false
                }
                guard allowedBrowser == browser, host == domain.lowercased() else { return false }
                guard let pathPrefix else { return true }
                return matchesPathPrefix(path: path, prefix: pathPrefix)
            } ? .allowed : .blocked
        }
    }

    /// True when `path` is exactly `prefix`, or `prefix` followed by a `/`
    /// segment boundary — a plain `hasPrefix` would also match an unrelated
    /// sibling path that merely shares the same leading characters (e.g.
    /// prefix `/project/abc123` matching `/project/abc1234-other`).
    private static func matchesPathPrefix(path: String, prefix: String) -> Bool {
        guard path.hasPrefix(prefix) else { return false }
        if path.count == prefix.count { return true }
        return path[path.index(path.startIndex, offsetBy: prefix.count)] == "/"
    }
}
