import Foundation

// Headless companion to the app: runs the same catalog, prints what each rule
// would claim, and shows anything Safety refused. Deletes nothing, ever.

let onlyTier: Tier? = {
    guard let arg = CommandLine.arguments.dropFirst().first else { return nil }
    switch arg {
    case "safe": return .safe
    case "review": return .review
    case "caution": return .caution
    default: return nil
    }
}()

func human(_ b: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .file
    return f.string(fromByteCount: b)
}

var grand: Int64 = 0
var rejections: [(String, String, String)] = []

for tier in Tier.allCases {
    if let onlyTier, tier != onlyTier { continue }
    let defs = Catalog.all.filter { $0.tier == tier }
    print("\n══ \(tier.title.uppercased()) ══")
    var tierTotal: Int64 = 0

    for def in defs {
        var blocked: String? = nil
        for proc in def.requiresQuit where Shell.isRunning(proc) { blocked = proc; break }

        let found = def.discover()
        var approved: [String] = []
        for p in found {
            switch Safety.approve(p, projectArtifact: def.projectArtifact) {
            case .approved: approved.append(p)
            case .rejected(let why):
                if why != "does not exist" { rejections.append((def.id, p, why)) }
            }
        }
        let bytes = Shell.sizeOnDisk(approved)
        tierTotal += bytes
        guard bytes > 0 || blocked != nil else { continue }

        let flag = blocked.map { " [blocked: \($0) running]" } ?? ""
        print(String(format: "  %-10s %-40s %s%@",
                     (def.id as NSString).utf8String!,
                     (def.name as NSString).utf8String!,
                     (human(bytes) as NSString).utf8String!,
                     flag as NSString))
        for p in approved.prefix(4) {
            print("             · \(Fmt.compactPath(p))")
        }
        if approved.count > 4 { print("             · … \(approved.count - 4) more") }
    }
    print("  ── tier total: \(human(tierTotal))")
    grand += tierTotal
}

print("\nTOTAL RECLAIMABLE: \(human(grand))")

if !rejections.isEmpty {
    print("\n── Safety refusals (\(rejections.count)) ──")
    for (rule, path, why) in rejections.prefix(40) {
        print("  \(rule): \(why)  ← \(Fmt.compactPath(path))")
    }
}
