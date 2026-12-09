import Foundation

/// Parses the allowlist YAML text (a flat top-level list of `app`/`site`
/// map entries) into structured `AllowlistEntry` values.
public enum AllowlistParser {
    public static func parse(_ yaml: String) throws -> [AllowlistEntry] {
        var blocks: [[String: String]] = []
        var current: [String: String]?

        for rawLine in yaml.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            let isNewEntry = line.hasPrefix("- ")
            let fieldLine = isNewEntry ? String(line.dropFirst(2)) : line

            if isNewEntry {
                if let current { blocks.append(current) }
                current = [:]
            }

            let parts = fieldLine.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            current?[key] = value
        }
        if let current { blocks.append(current) }

        return try blocks.map(entry(from:))
    }

    private static func entry(from fields: [String: String]) throws -> AllowlistEntry {
        switch fields["type"] {
        case "app":
            guard let bundleID = fields["bundle_id"] else {
                throw AllowlistParseError(reason: "app entry missing bundle_id")
            }
            return .app(bundleID: bundleID)
        case "site":
            guard let browser = fields["browser"], let domain = fields["domain"] else {
                throw AllowlistParseError(reason: "site entry missing browser or domain")
            }
            return .site(browser: browser, domain: domain, pathPrefix: fields["path_prefix"])
        default:
            throw AllowlistParseError(reason: "unknown or missing entry type: \(fields["type"] ?? "<none>")")
        }
    }
}
