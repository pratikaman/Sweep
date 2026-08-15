import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var rules: [RuleState]
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaning = false
    @Published private(set) var progress = 0.0
    @Published private(set) var activity = ""
    @Published private(set) var hasScanned = false

    @Published private(set) var volumeTotal: Int64 = 0
    @Published private(set) var volumeFree: Int64 = 0
    @Published private(set) var freeAtScan: Int64 = 0

    @Published var dryRun = false
    @Published var expanded: Set<String> = []
    @Published var lastReport: CleanReport?

    private let log = Logger()

    init() {
        rules = Catalog.all.map { RuleState(def: $0) }
        refreshVolume()
    }

    // MARK: - Derived

    var selectedBytes: Int64 { rules.filter(\.selected).reduce(0) { $0 + $1.bytes } }
    var selectedCount: Int { rules.filter { $0.selected && $0.bytes > 0 }.count }
    var reclaimableBytes: Int64 { rules.reduce(0) { $0 + $1.bytes } }
    var isBusy: Bool { isScanning || isCleaning }

    func rules(in tier: Tier) -> [RuleState] {
        rules.filter { $0.def.tier == tier && $0.bytes > 0 }
             .sorted { $0.bytes > $1.bytes }
    }

    func tierBytes(_ tier: Tier) -> Int64 {
        rules.filter { $0.def.tier == tier }.reduce(0) { $0 + $1.bytes }
    }

    func tierSelectedBytes(_ tier: Tier) -> Int64 {
        rules.filter { $0.def.tier == tier && $0.selected }.reduce(0) { $0 + $1.bytes }
    }

    // MARK: - Selection

    func toggle(_ id: String) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        guard rules[i].isActionable else { return }
        rules[i].selected.toggle()
    }

    func setSelection(tier: Tier, to on: Bool) {
        for i in rules.indices where rules[i].def.tier == tier && rules[i].isActionable {
            rules[i].selected = on
        }
    }

    // MARK: - Scan

    func scan() {
        guard !isBusy else { return }
        isScanning = true
        progress = 0
        activity = "Preparing…"
        lastReport = nil
        for i in rules.indices {
            rules[i].scanned = false
            rules[i].bytes = 0
            rules[i].paths = []
            rules[i].blockedBy = nil
            rules[i].cleaned = false
            rules[i].freed = 0
        }

        let defs = rules.map(\.def)
        Task {
            let total = Double(defs.count)
            var done = 0.0

            await withTaskGroup(of: (String, [String], Int64, String?).self) { group in
                var pending = defs.makeIterator()
                let lanes = 5

                func launch(_ def: RuleDef?) {
                    guard let def else { return }
                    group.addTask(priority: .userInitiated) {
                        // A rule whose owning app is live still gets measured, so the row can
                        // show what quitting that app would buy. It just cannot be selected.
                        var blocked: String? = nil
                        for proc in def.requiresQuit where Shell.isRunning(proc) {
                            blocked = proc
                            break
                        }
                        let found = def.discover()
                        let approved = found.filter {
                            Safety.isApproved($0, projectArtifact: def.projectArtifact)
                        }
                        return (def.id, approved, Shell.sizeOnDisk(approved), blocked)
                    }
                }

                for _ in 0 ..< lanes { launch(pending.next()) }

                for await (id, paths, bytes, blocked) in group {
                    if let i = rules.firstIndex(where: { $0.id == id }) {
                        rules[i].paths = paths
                        rules[i].bytes = bytes
                        rules[i].blockedBy = blocked
                        rules[i].scanned = true
                        rules[i].selected = blocked == nil && bytes > 0 && rules[i].def.tier.autoSelect
                        activity = rules[i].def.name
                    }
                    done += 1
                    progress = done / total
                    launch(pending.next())
                }
            }

            refreshVolume()
            freeAtScan = volumeFree
            activity = ""
            progress = 1
            isScanning = false
            hasScanned = true
        }
    }

    // MARK: - Clean

    struct CleanReport {
        var freed: Int64
        var items: Int
        var failures: [String]
        var dryRun: Bool
    }

    func clean() {
        guard !isBusy else { return }
        let targets = rules.filter { $0.selected && $0.isActionable }
        guard !targets.isEmpty else { return }

        isCleaning = true
        progress = 0
        let wasDryRun = dryRun
        log.start(dryRun: wasDryRun)

        Task {
            var freedTotal: Int64 = 0
            var itemCount = 0
            var failures: [String] = []
            let total = Double(targets.count)

            for (n, target) in targets.enumerated() {
                activity = target.def.name
                progress = Double(n) / total

                let def = target.def
                let paths = target.paths
                let before = target.bytes

                let (freed, failed) = await Task.detached(priority: .userInitiated) { () -> (Int64, [String]) in
                    var failed: [String] = []

                    if wasDryRun {
                        for p in paths { Logger.shared.line("WOULD REMOVE  \(p)") }
                        return (before, [])
                    }

                    if let cmd = def.command {
                        Logger.shared.line("RUN           \(cmd.tool) \(cmd.args.joined(separator: " "))")
                        _ = Shell.run(cmd.tool, cmd.args)
                    }

                    for p in paths {
                        // Re-validate: the world may have changed since the scan.
                        guard Safety.isApproved(p, projectArtifact: def.projectArtifact) else {
                            if FileManager.default.fileExists(atPath: p) { failed.append(p) }
                            continue
                        }
                        if Shell.forceRemove(p) {
                            Logger.shared.line("REMOVED       \(p)")
                        } else {
                            Logger.shared.line("FAILED        \(p)")
                            failed.append(p)
                        }
                    }
                    let remaining = Shell.sizeOnDisk(paths)
                    return (max(0, before - remaining), failed)
                }.value

                freedTotal += freed
                itemCount += paths.count
                failures += failed

                if let i = rules.firstIndex(where: { $0.id == target.id }) {
                    rules[i].freed = freed
                    rules[i].cleaned = true
                    if !wasDryRun {
                        rules[i].bytes = max(0, before - freed)
                        rules[i].selected = false
                        if rules[i].bytes == 0 { rules[i].paths = [] }
                    }
                }
            }

            progress = 1
            activity = ""
            refreshVolume()
            log.finish(freed: freedTotal, items: itemCount)
            lastReport = CleanReport(freed: freedTotal, items: itemCount,
                                     failures: failures, dryRun: wasDryRun)
            isCleaning = false
        }
    }

    // MARK: - Volume

    func refreshVolume() {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]) else { return }
        volumeTotal = Int64(v.volumeTotalCapacity ?? 0)
        volumeFree = v.volumeAvailableCapacityForImportantUsage ?? 0
    }

    var logPath: String { Logger.path }
}

/// Append-only record of everything Sweep removed, so a surprise is always traceable.
final class Logger: @unchecked Sendable {
    static let shared = Logger()
    static let path = NSHomeDirectory() + "/Library/Logs/Sweep.log"

    private let queue = DispatchQueue(label: "sweep.log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    func start(dryRun: Bool) {
        line("")
        line("=== Sweep run \(Logger.stamp.string(from: Date()))\(dryRun ? " (DRY RUN)" : "") ===")
    }

    func finish(freed: Int64, items: Int) {
        line("=== Freed \(Fmt.bytes(freed)) across \(items) paths ===")
    }

    func line(_ s: String) {
        queue.async {
            let text = s.isEmpty ? "\n" : "\(Logger.stamp.string(from: Date()))  \(s)\n"
            guard let data = text.data(using: .utf8) else { return }
            let fm = FileManager.default
            if !fm.fileExists(atPath: Logger.path) {
                fm.createFile(atPath: Logger.path, contents: data)
            } else if let h = FileHandle(forWritingAtPath: Logger.path) {
                h.seekToEndOfFile()
                h.write(data)
                try? h.close()
            }
        }
    }
}
