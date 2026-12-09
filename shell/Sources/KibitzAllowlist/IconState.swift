import Foundation

/// The floating icon's visible state, derived from a single gate decision —
/// pure, Shell-local, and independent of any Brain round-trip. `allowed`
/// carries an identity label (what app/site was captured) so the icon can
/// show it via tooltip or inline label; `blocked` carries no identity info,
/// so nothing about what was blocked ever leaks into the visible state.
public enum IconState: Equatable {
    case allowed(identityLabel: String)
    case blocked

    public static func from(decision: AllowlistDecision, focus: Focus) -> IconState {
        guard decision == .allowed else { return .blocked }
        switch focus {
        case .app(let bundleID):
            return .allowed(identityLabel: bundleID)
        case .site(_, let url):
            let components = URLComponents(string: url)
            let host = components?.host ?? url
            let path = components?.path ?? ""
            let isBareDomain = path.isEmpty || path == "/"
            return .allowed(identityLabel: isBareDomain ? host : "\(host)\(path)")
        }
    }
}
