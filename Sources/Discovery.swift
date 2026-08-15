import Foundation

/// Path-finding primitives shared by the catalog.
enum Disco {
    static let fm = FileManager.default
    static let home = NSHomeDirectory()

    /// Expand a leading `~`.
    static func h(_ p: String) -> String {
        p.hasPrefix("~") ? home + p.dropFirst() : p
    }

    /// Keep only the paths that are actually on disk.
    static func live(_ paths: [String]) -> [String] {
        paths.map(h).filter { fm.fileExists(atPath: $0) }
    }

    static func children(of dir: String, includeHidden: Bool = true) -> [String] {
        let d = h(dir)
        guard let names = try? fm.contentsOfDirectory(atPath: d) else { return [] }
        return names
            .filter { includeHidden || !$0.hasPrefix(".") }
            .filter { $0 != ".DS_Store" }
            .map { d + "/" + $0 }
            .sorted()
    }

    static func modified(_ path: String) -> Date {
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return .distantPast }
        return (attrs[.modificationDate] as? Date) ?? .distantPast
    }

    static func olderThan(_ days: Int, _ paths: [String]) -> [String] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        return paths.filter { modified($0) < cutoff }
    }

    /// Group sibling directories by a stable key and return everything except the
    /// newest member of each group. Used for versioned caches — SDK device support,
    /// browser builds, Homebrew cellar versions — where only the latest is live.
    static func allButNewest(_ paths: [String], key: (String) -> String) -> [String] {
        var groups: [String: [String]] = [:]
        for p in paths { groups[key((p as NSString).lastPathComponent), default: []].append(p) }
        return groups.values.flatMap { group -> [String] in
            guard group.count > 1 else { return [] }
            let sorted = group.sorted { rank($0) < rank($1) }
            return Array(sorted.dropLast())
        }
    }

    /// Order by trailing build number when there is one, otherwise by mtime.
    private static func rank(_ path: String) -> Double {
        let base = (path as NSString).lastPathComponent
        if let n = base.split(whereSeparator: { !$0.isNumber }).last.flatMap({ Double($0) }),
           base.rangeOfCharacter(from: .decimalDigits) != nil {
            return n
        }
        return modified(path).timeIntervalSince1970
    }

    // MARK: - Installed applications

    /// Every app bundle macOS can see, as (normalised name, bundle id).
    ///
    /// Spotlight is the authority here — an app installed outside /Applications still
    /// counts, and mistaking it for uninstalled is how a cleaner eats live data.
    /// The directory walk is a fallback for when the index is stale or disabled.
    static let installedApps: (names: Set<String>, ids: Set<String>) = {
        var names = Set<String>(), ids = Set<String>()

        func absorb(bundle: String) {
            let base = (bundle as NSString).lastPathComponent
            guard base.hasSuffix(".app") else { return }
            names.insert(normalise(String(base.dropLast(4))))
            if let d = NSDictionary(contentsOfFile: bundle + "/Contents/Info.plist") {
                if let bid = d["CFBundleIdentifier"] as? String { ids.insert(bid.lowercased()) }
                if let n = d["CFBundleName"] as? String { names.insert(normalise(n)) }
            }
        }

        let spotlight = Shell.run("/usr/bin/mdfind",
                                  ["kMDItemContentType == 'com.apple.application-bundle'"])
        for line in spotlight.out.split(separator: "\n") {
            let path = String(line)
            guard path.hasSuffix(".app") else { continue }
            // Skip helpers nested inside another bundle — they are not separately installed.
            let parent = (path as NSString).deletingLastPathComponent
            if parent.contains(".app/") || parent.hasSuffix(".app") {
                names.insert(normalise(String((path as NSString).lastPathComponent.dropLast(4))))
                continue
            }
            absorb(bundle: path)
        }

        for root in ["/Applications", "/Applications/Utilities", "/System/Applications",
                     "/System/Applications/Utilities", home + "/Applications"] {
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for e in entries where e.hasSuffix(".app") { absorb(bundle: root + "/" + e) }
        }

        return (names, ids)
    }()

    static func normalise(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Directory names under Application Support / Caches that belong to the system,
    /// to command-line tools, or to shared frameworks — never to a removable app.
    private static let neverOrphan: Set<String> = [
        "caches", "crashreporter", "mobilesync", "addressbook", "syncservices",
        "knowledge", "callhistorydb", "callhistorytransactions", "icdd", "clouddocs",
        "com", "apple", "iclouddrive", "fontcollections", "screensharing", "spotlight",
        "quicklook", "coresimulator", "developer", "provisioningprofiles",
        // language / tooling homes that outlive any single .app
        "virtualenv", "pip", "python", "node", "npm", "yarn", "pnpm", "go", "rustup",
        "cargo", "gem", "bundler", "composer", "maven", "gradle", "kotlin",
        "jetbrains", "google", "microsoft", "adobe", "docker", "kubernetes", "helm",
        "gh", "git", "gnupg", "ssh", "netskope", "tailscale", "zoomus",
        "firebase", "supabase", "vercel", "netlify", "ngrok", "cloudflared",
        "claude", "anthropic", "openai", "ollama", "lmstudio",
    ]

    /// Application Support / Containers / Caches folders with no matching installed app.
    /// Deliberately conservative: only sizeable folders, only ones untouched for months,
    /// and never anything that looks like a toolchain home.
    static func orphanedAppData(minBytes: Int64 = 20 * 1024 * 1024, staleDays: Int = 90) -> [String] {
        let apps = installedApps
        var out: [String] = []
        let cutoff = Date().addingTimeInterval(-Double(staleDays) * 86_400)

        // Bundle-id-keyed: ~/Library/Containers and ~/Library/Caches
        for dir in ["~/Library/Containers", "~/Library/Caches", "~/Library/HTTPStorages"] {
            for p in children(of: dir) {
                let base = (p as NSString).lastPathComponent
                guard base.contains("."), !base.hasPrefix("com.apple.") else { continue }
                let id = base.replacingOccurrences(of: ".savedState", with: "").lowercased()
                guard !apps.ids.contains(id) else { continue }
                // A bundle id whose last segment matches an installed app name is still live.
                let tail = normalise(id.split(separator: ".").last.map(String.init) ?? "")
                guard !apps.names.contains(tail), !neverOrphan.contains(tail) else { continue }
                guard modified(p) < cutoff else { continue }
                out.append(p)
            }
        }

        // Name-keyed: ~/Library/Application Support
        for p in children(of: "~/Library/Application Support") {
            let base = (p as NSString).lastPathComponent
            guard !base.hasPrefix("com.apple."), !base.hasPrefix(".") else { continue }
            let n = normalise(base)
            guard !n.isEmpty, !apps.names.contains(n), !neverOrphan.contains(n) else { continue }
            // Bundle-id-shaped names are checked against installed ids too.
            if base.contains("."), apps.ids.contains(base.lowercased()) { continue }
            guard modified(p) < cutoff else { continue }
            out.append(p)
        }

        // Filter by size last — it is the expensive step.
        return out.filter { Shell.sizeOnDisk([$0]) >= minBytes }
    }

    // MARK: - Simulators

    /// Simulator devices whose runtime has been uninstalled.
    static func unavailableSimulators() -> [String] {
        let r = Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "--json"])
        guard let data = r.out.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let byRuntime = root["devices"] as? [String: [[String: Any]]] else { return [] }

        let base = home + "/Library/Developer/CoreSimulator/Devices/"
        var out: [String] = []
        for (_, devices) in byRuntime {
            for d in devices {
                let available = (d["isAvailable"] as? Bool) ?? true
                guard !available, let udid = d["udid"] as? String else { continue }
                let path = base + udid
                if fm.fileExists(atPath: path) { out.append(path) }
            }
        }
        return out
    }

    /// Old `iOS DeviceSupport` symbol caches — one folder per OS build, only the
    /// newest per device+OS is needed.
    static func staleDeviceSupport() -> [String] {
        var out: [String] = []
        for platform in ["iOS", "watchOS", "tvOS", "visionOS"] {
            let dir = "~/Library/Developer/Xcode/\(platform) DeviceSupport"
            let kids = children(of: dir)
            // "iPhone18,3 27.0 (24A5408d)" → key "iPhone18,3 27.0"
            out += allButNewest(kids) { name in
                name.components(separatedBy: " (").first ?? name
            }
        }
        return out
    }

    // MARK: - Homebrew

    static var brewPrefix: String? {
        for p in ["/opt/homebrew", "/usr/local"] where fm.fileExists(atPath: p + "/Cellar") { return p }
        return nil
    }

    /// Installer packages Homebrew keeps after a cask is already installed.
    /// The uninstall receipt lives in `.metadata`, so the payload is dead weight.
    static func brewCaskInstallers() -> [String] {
        guard let prefix = brewPrefix else { return [] }
        var out: [String] = []
        for cask in children(of: prefix + "/Caskroom") {
            guard fm.fileExists(atPath: cask + "/.metadata") else { continue }
            for version in children(of: cask) where !(version as NSString).lastPathComponent.hasPrefix(".") {
                for artifact in children(of: version) {
                    let ext = (artifact as NSString).pathExtension.lowercased()
                    if ["pkg", "dmg", "zip", "tar", "gz", "xz"].contains(ext) { out.append(artifact) }
                }
            }
        }
        return out
    }

    /// Superseded versions in the Cellar that `brew cleanup` would remove.
    static func brewOldCellarVersions() -> [String] {
        guard let prefix = brewPrefix else { return [] }
        var out: [String] = []
        for formula in children(of: prefix + "/Cellar") {
            let versions = children(of: formula).filter {
                var isDir: ObjCBool = false
                fm.fileExists(atPath: $0, isDirectory: &isDir)
                return isDir.boolValue
            }
            guard versions.count > 1 else { continue }
            let sorted = versions.sorted {
                ($0 as NSString).lastPathComponent
                    .compare(($1 as NSString).lastPathComponent, options: .numeric) == .orderedAscending
            }
            out += sorted.dropLast()
        }
        return out
    }

    // MARK: - Project artifacts

    /// Roots Sweep will walk looking for build output. Persisted in defaults.
    static var projectRoots: [String] {
        get {
            let stored = UserDefaults.standard.stringArray(forKey: "projectRoots")
            return stored ?? [home + "/Documents", home + "/Downloads", home + "/Desktop", home + "/Developer"]
        }
        set { UserDefaults.standard.set(newValue, forKey: "projectRoots") }
    }

    static var projectStaleDays: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: "projectStaleDays")
            return v == 0 ? 60 : v
        }
        set { UserDefaults.standard.set(newValue, forKey: "projectStaleDays") }
    }

    /// Directories that already belong to a larger artefact. A `__pycache__` inside a
    /// virtualenv, or a `target/` inside `node_modules`, must not be offered separately —
    /// it double-counts against the rule that owns the enclosing directory, and deleting
    /// it on its own accomplishes nothing.
    private static let enclosingArtefacts = [
        "/node_modules/", "/.venv/", "/venv/", "/target/", "/Pods/",
        "/site-packages/", "/.git/", "/.next/", "/DerivedData/", "/.dart_tool/",
    ]

    static func staleProjectDirs(named names: [String], requiringSibling sibling: String? = nil) -> [String] {
        let found = Shell.findDirs(named: names, under: projectRoots.filter { fm.fileExists(atPath: $0) })
            .filter { path in !enclosingArtefacts.contains { path.contains($0) } }

        let filtered: [String]
        if let sibling {
            filtered = found.filter {
                let parent = ($0 as NSString).deletingLastPathComponent
                return fm.fileExists(atPath: parent + "/" + sibling)
            }
        } else {
            filtered = found
        }
        return olderThan(projectStaleDays, filtered)
    }

    // MARK: - Misc

    /// Node versions under nvm other than the default/current one.
    static func oldNodeVersions() -> [String] {
        let versions = children(of: "~/.nvm/versions/node")
        guard versions.count > 1 else { return [] }

        // Anything nvm's default alias or `current` symlink names, plus the newest
        // installed version, stays. Everything else is a superseded runtime.
        var pinned: [String] = []
        if let alias = try? String(contentsOfFile: h("~/.nvm/alias/default"), encoding: .utf8) {
            pinned.append(alias.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let current = try? fm.destinationOfSymbolicLink(atPath: h("~/.nvm/current")) {
            pinned.append((current as NSString).lastPathComponent)
        }
        let sorted = versions.sorted {
            ($0 as NSString).lastPathComponent.compare(($1 as NSString).lastPathComponent, options: .numeric) == .orderedAscending
        }
        if let newest = sorted.last { pinned.append((newest as NSString).lastPathComponent) }

        return versions.filter { p in
            let v = (p as NSString).lastPathComponent          // e.g. "v22.22.1"
            // A pin of "22" or "lts/*" should protect "v22.22.1".
            return !pinned.contains { pin in
                !pin.isEmpty && (v == pin || v.hasPrefix("v" + pin + ".") || v == "v" + pin)
            }
        }
    }

    /// Log files nobody will read again.
    static func oldLogs(days: Int = 30) -> [String] {
        let r = Shell.run("/usr/bin/find", [h("~/Library/Logs"), "-type", "f", "-mtime", "+\(days)", "-print"])
        return r.out.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }
}
