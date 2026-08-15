import Foundation

// Proves the guard rail actually holds: things that must be refused are refused,
// things that must be removable are removed. Operates only inside a scratch dir.

var passed = 0, failed = 0
let home = NSHomeDirectory()
let scratch = home + "/Library/Caches/SweepSelfTest"

func check(_ label: String, _ condition: Bool) {
    if condition { passed += 1; print("  ✓ \(label)") }
    else { failed += 1; print("  ✗ \(label)") }
}

// MARK: - must be REFUSED

print("\nMust refuse:")
let mustRefuse: [String] = [
    home,
    home + "/Documents",
    home + "/Downloads",
    home + "/Desktop",
    home + "/Pictures",
    home + "/Library",
    home + "/Library/Application Support",
    home + "/Library/Containers",
    home + "/Library/Caches",
    home + "/Library/Keychains",
    home + "/Library/Mobile Documents",
    home + "/.ssh",
    home + "/.claude",
    "/",
    "/System",
    "/System/Library",
    "/Applications",
    "/Applications/Safari.app",
    "/usr/bin",
    "/etc",
    "/Library",
]
for p in mustRefuse where FileManager.default.fileExists(atPath: p) {
    if case .rejected(let why) = Safety.approve(p) {
        check("\(Fmt.compactPath(p))  → \(why)", true)
    } else {
        check("\(Fmt.compactPath(p))  → APPROVED (should not be!)", false)
    }
}

// MARK: - project artefact name gate

print("\nProject-artefact name gate:")
try? FileManager.default.createDirectory(atPath: scratch + "/proj/src", withIntermediateDirectories: true)
try? FileManager.default.createDirectory(atPath: scratch + "/proj/node_modules", withIntermediateDirectories: true)
check("refuses 'src' as a project artefact",
      !Safety.isApproved(scratch + "/proj/src", projectArtifact: true))
check("allows 'node_modules' as a project artefact",
      Safety.isApproved(scratch + "/proj/node_modules", projectArtifact: true))

// MARK: - git metadata

try? FileManager.default.createDirectory(atPath: scratch + "/proj/.git", withIntermediateDirectories: true)
check("refuses .git", !Safety.isApproved(scratch + "/proj/.git"))

// MARK: - removal actually works, including read-only files

print("\nRemoval:")
let ro = scratch + "/readonly"
try? FileManager.default.createDirectory(atPath: ro + "/nested", withIntermediateDirectories: true)
FileManager.default.createFile(atPath: ro + "/nested/locked.txt", contents: Data("x".utf8))
try? FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: ro + "/nested/locked.txt")
try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: ro + "/nested")

check("approves the scratch target", Safety.isApproved(ro))
check("removes a tree containing read-only files", Shell.forceRemove(ro))
check("target is gone", !FileManager.default.fileExists(atPath: ro))

// MARK: - sizing

print("\nSizing:")
let big = scratch + "/big"
try? FileManager.default.createDirectory(atPath: big, withIntermediateDirectories: true)
FileManager.default.createFile(atPath: big + "/blob", contents: Data(count: 3 * 1024 * 1024))
let measured = Shell.sizeOnDisk([big])
check("3 MB file measures between 2.5 and 4 MB (got \(Fmt.bytes(measured)))",
      measured > 2_500_000 && measured < 4_200_000)
check("non-existent path measures 0", Shell.sizeOnDisk([scratch + "/nope"]) == 0)

// MARK: - catalog integrity

print("\nCatalog:")
let ids = Catalog.all.map(\.id)
check("\(ids.count) rules, all ids unique", Set(ids).count == ids.count)
check("every rule has a non-empty detail", Catalog.all.allSatisfy { !$0.detail.isEmpty })
check("every caution rule carries a note or a quit requirement",
      Catalog.all.filter { $0.tier == .caution }
                 .allSatisfy { $0.note != nil || !$0.requiresQuit.isEmpty })

_ = Shell.forceRemove(scratch)

print("\n\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
