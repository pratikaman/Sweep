import SwiftUI

enum Tier: Int, CaseIterable, Identifiable, Comparable {
    case safe, review, caution

    var id: Int { rawValue }
    static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .safe:    return "Safe"
        case .review:  return "Review"
        case .caution: return "Caution"
        }
    }

    var blurb: String {
        switch self {
        case .safe:    return "Regenerable caches. Tools rebuild these on next use."
        case .review:  return "Permanent, but replaceable — a rebuild or re-download away."
        case .caution: return "Large and deliberate. Read the note before selecting."
        }
    }

    var symbol: String {
        switch self {
        case .safe:    return "checkmark.shield.fill"
        case .review:  return "eye.fill"
        case .caution: return "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .safe:    return .green
        case .review:  return .blue
        case .caution: return .orange
        }
    }

    /// Selected by default when a scan finishes.
    var autoSelect: Bool { self == .safe }
}

/// A static description of something Sweep knows how to reclaim.
struct RuleDef: Identifiable {
    let id: String
    let name: String
    let detail: String
    let group: String
    let tier: Tier
    /// Resolves the concrete paths this rule owns right now.
    let discover: () -> [String]
    /// Run instead of deleting paths directly (e.g. `simctl delete unavailable`).
    var command: (tool: String, args: [String])? = nil
    /// Paths came out of a project tree and must match a known artifact name.
    var projectArtifact: Bool = false
    /// Process names that must not be running for this rule to be safe.
    var requiresQuit: [String] = []
    /// Shown inline under the row.
    var note: String? = nil
}

/// Live state for one rule during a session.
struct RuleState: Identifiable {
    let def: RuleDef
    var id: String { def.id }

    var paths: [String] = []
    var bytes: Int64 = 0
    var selected = false
    var scanned = false
    var freed: Int64 = 0
    var cleaned = false
    var blockedBy: String? = nil

    var isActionable: Bool { scanned && bytes > 0 && blockedBy == nil }
}

enum Fmt {
    static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useGB, .useMB, .useKB]
        return f
    }()

    static func bytes(_ v: Int64) -> String {
        v <= 0 ? "—" : byteFormatter.string(fromByteCount: v)
    }

    static func compactPath(_ p: String) -> String {
        let home = NSHomeDirectory()
        return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }
}
