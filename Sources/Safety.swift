import Foundation

/// The last line of defence. Every path Sweep is about to delete passes through
/// `Safety.approve` first, no matter which rule produced it. A rule with a buggy
/// discovery closure should be unable to destroy anything that matters.
enum Safety {
    static let home = NSHomeDirectory()

    /// Deletion is confined to these subtrees.
    private static let allowedRoots: [String] = [
        home,
        "/opt/homebrew/Caskroom",
        "/opt/homebrew/Cellar",
        "/usr/local/Caskroom",
        "/usr/local/Cellar",
    ]

    /// Never removed, even if a rule names them exactly.
    private static let protectedExact: Set<String> = {
        var s: Set<String> = ["/", "/System", "/Library", "/Users", "/Applications", "/opt", "/usr", "/private", "/var", "/etc", "/bin", "/sbin"]
        for p in [
            "", "/Library", "/Documents", "/Downloads", "/Desktop", "/Pictures", "/Movies",
            "/Music", "/Public", "/Applications", "/Developer",
            "/Library/Application Support", "/Library/Containers", "/Library/Caches",
            "/Library/Preferences", "/Library/Keychains", "/Library/Group Containers",
            "/Library/Mobile Documents", "/Library/CloudStorage", "/Library/Logs",
            "/Library/Developer", "/Library/Developer/Xcode", "/Library/Developer/CoreSimulator",
            "/Library/Android", "/Library/Android/sdk", "/Library/Arduino15",
            "/.Trash", "/.ssh", "/.gnupg", "/.aws", "/.config", "/.claude", "/.claude-sidekick",
            "/.cache", "/.local", "/.cargo", "/.gradle", "/.npm", "/.m2", "/.nvm", "/.pyenv",
            "/.android", "/.ollama", "/.lmstudio", "/.docker", "/.transformerlab",
        ] { s.insert(home + p) }
        return s
    }()

    /// Subtrees that are user data by definition. Nothing inside them is ever a cache.
    private static let protectedPrefixes: [String] = [
        "/System", "/Applications", "/private/var/db", "/Library/Apple",
        home + "/Library/Mobile Documents",   // iCloud Drive
        home + "/Library/CloudStorage",       // Dropbox / Drive / OneDrive mirrors
        home + "/Library/Keychains",
        home + "/Library/Messages",
        home + "/Library/Mail",
        home + "/Library/Photos",
        home + "/Pictures",
        home + "/.ssh",
        home + "/.gnupg",
        home + "/.aws",
    ]

    /// Basenames a discovery closure is allowed to hand back from inside a project tree.
    /// Guards against a `find` mistake sweeping up source directories.
    private static let projectArtifactNames: Set<String> = [
        "node_modules", "target", ".venv", "venv", "Pods", ".next", ".turbo",
        ".parcel-cache", ".svelte-kit", ".nuxt", ".output", "DerivedData",
        ".gradle", "build", ".dart_tool", "__pycache__", ".pytest_cache", ".mypy_cache",
    ]

    enum Verdict {
        case approved
        case rejected(String)
    }

    static func approve(_ raw: String, projectArtifact: Bool = false) -> Verdict {
        let path = (raw as NSString).standardizingPath

        guard path.hasPrefix("/") else { return .rejected("not absolute") }
        guard !path.contains("/../") else { return .rejected("contains ..") }
        guard FileManager.default.fileExists(atPath: path) else { return .rejected("does not exist") }

        guard allowedRoots.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else {
            return .rejected("outside allowed roots")
        }
        guard !protectedExact.contains(path) else { return .rejected("protected directory") }
        guard !protectedPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else {
            return .rejected("protected subtree")
        }

        // A visible top-level item in the home folder is never a cache.
        let rel = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : ""
        if !rel.isEmpty {
            let comps = rel.split(separator: "/")
            if comps.count == 1 && !comps[0].hasPrefix(".") {
                return .rejected("top-level home item")
            }
        }

        // A symlink must not be a door out of the sandbox.
        let resolved = (path as NSString).resolvingSymlinksInPath
        if resolved != path {
            guard allowedRoots.contains(where: { resolved == $0 || resolved.hasPrefix($0 + "/") }) else {
                return .rejected("symlink escapes allowed roots")
            }
        }

        if projectArtifact {
            let base = (path as NSString).lastPathComponent
            guard projectArtifactNames.contains(base) else {
                return .rejected("unexpected artifact name '\(base)'")
            }
        }

        // Never remove version control metadata or its parent.
        guard (path as NSString).lastPathComponent != ".git" else { return .rejected("git metadata") }

        return .approved
    }

    static func isApproved(_ path: String, projectArtifact: Bool = false) -> Bool {
        if case .approved = approve(path, projectArtifact: projectArtifact) { return true }
        return false
    }
}
