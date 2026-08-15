import Foundation

/// Thin, dependency-free wrapper around child processes.
/// Everything Sweep does that isn't pure FileManager work goes through here.
enum Shell {
    struct Result {
        let status: Int32
        let out: String
        var ok: Bool { status == 0 }
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> Result {
        guard FileManager.default.isExecutableFile(atPath: tool) else {
            return Result(status: -1, out: "")
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: tool)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice
        do { try proc.run() } catch { return Result(status: -1, out: "") }
        // Drain before waiting: a full pipe buffer would otherwise deadlock the child.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return Result(status: proc.terminationStatus, out: String(decoding: data, as: UTF8.self))
    }

    /// Bytes actually occupied on disk by `paths`, via `du`. Sparse files (Docker.raw)
    /// report their real footprint this way, which `FileManager` attributes do not.
    static func sizeOnDisk(_ paths: [String]) -> Int64 {
        let fm = FileManager.default
        let existing = paths.filter { fm.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return 0 }

        var totalKB: Int64 = 0
        for chunk in existing.chunked(into: 150) {
            let r = run("/usr/bin/du", ["-sckx"] + chunk)
            var chunkKB: Int64 = 0
            for line in r.out.split(separator: "\n") {
                let parts = line.split(separator: "\t", maxSplits: 1)
                guard parts.count == 2, let kb = Int64(parts[0].trimmingCharacters(in: .whitespaces)) else { continue }
                if parts[1] == "total" { chunkKB = kb }
            }
            totalKB += chunkKB
        }
        return totalKB * 1024
    }

    /// Directories named `name` under `roots`, not descending into matches.
    static func findDirs(named names: [String], under roots: [String], maxDepth: Int = 6) -> [String] {
        let fm = FileManager.default
        let liveRoots = roots.filter { fm.fileExists(atPath: $0) }
        guard !liveRoots.isEmpty, !names.isEmpty else { return [] }

        var args = liveRoots + ["-maxdepth", "\(maxDepth)", "-type", "d", "("]
        for (i, n) in names.enumerated() {
            if i > 0 { args.append("-o") }
            args += ["-name", n]
        }
        args += [")", "-prune", "-print"]

        return run("/usr/bin/find", args)
            .out
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// Recursively clear the user-write bit, then remove. Code-signed bundles cached by
    /// tools like dotslash ship read-only resources that defeat a plain removeItem.
    static func forceRemove(_ path: String) -> Bool {
        let fm = FileManager.default
        _ = run("/bin/chmod", ["-R", "u+w", path])
        do {
            try fm.removeItem(atPath: path)
            return true
        } catch {
            _ = run("/bin/rm", ["-rf", path])
        }
        guard fm.fileExists(atPath: path) else { return true }

        // macOS protects the container directories of sandboxed apps: the stub and its
        // containermanagerd metadata plist survive even once the contents are gone.
        // The space is back, so reporting a failure here would be a lie.
        return sizeOnDisk([path]) < 1_048_576
    }

    static func isRunning(_ processName: String) -> Bool {
        !run("/usr/bin/pgrep", ["-x", processName]).out
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
