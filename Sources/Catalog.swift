import Foundation

/// Everything Sweep knows how to reclaim.
///
/// Each rule resolves its own paths at scan time, so the catalog stays correct as
/// toolchains come and go — nothing here is a snapshot of one machine on one day.
enum Catalog {

    static func rule(_ id: String, _ name: String, _ detail: String, group: String,
                     tier: Tier, command: (tool: String, args: [String])? = nil,
                     projectArtifact: Bool = false, requiresQuit: [String] = [],
                     note: String? = nil, _ discover: @escaping () -> [String]) -> RuleDef {
        RuleDef(id: id, name: name, detail: detail, group: group, tier: tier,
                discover: discover, command: command, projectArtifact: projectArtifact,
                requiresQuit: requiresQuit, note: note)
    }

    static let all: [RuleDef] = xcode + packageManagers + toolchains + apps + projects + heavyweights

    // MARK: - Xcode & simulators

    static let xcode: [RuleDef] = [
        rule("xcode.derived", "Xcode DerivedData",
             "Intermediate build products and indexes. Xcode rebuilds them on the next build.",
             group: "Xcode", tier: .safe, requiresQuit: ["Xcode"]) {
            Disco.children(of: "~/Library/Developer/Xcode/DerivedData")
        },

        rule("xcode.previews", "SwiftUI Previews cache",
             "Rendered preview artefacts. Regenerated whenever a canvas opens.",
             group: "Xcode", tier: .safe, requiresQuit: ["Xcode"]) {
            Disco.live(["~/Library/Developer/Xcode/UserData/Previews"])
        },

        rule("xcode.devicesupport", "Stale device symbol caches",
             "Symbols for OS builds your devices have already moved past. Only the newest per device is kept.",
             group: "Xcode", tier: .safe, requiresQuit: ["Xcode"]) {
            Disco.staleDeviceSupport()
        },

        rule("xcode.sims", "Simulators with a missing runtime",
             "Simulator devices left behind when their iOS runtime was uninstalled — they cannot boot.",
             group: "Xcode", tier: .safe,
             command: ("/usr/bin/xcrun", ["simctl", "delete", "unavailable"]),
             requiresQuit: ["Simulator"]) {
            Disco.unavailableSimulators()
        },

        rule("xcode.simcache", "CoreSimulator caches",
             "Downloadable simulator assets and dyld caches.",
             group: "Xcode", tier: .safe, requiresQuit: ["Simulator"]) {
            Disco.live(["~/Library/Developer/CoreSimulator/Caches"])
        },

        rule("xcode.archives", "Xcode module & SDK caches",
             "Precompiled module and SDK stat caches shared across projects.",
             group: "Xcode", tier: .safe, requiresQuit: ["Xcode"]) {
            Disco.live(["~/Library/Caches/org.swift.swiftpm",
                        "~/Library/Caches/com.apple.dt.Xcode"])
        },
    ]

    // MARK: - Package managers

    static let packageManagers: [RuleDef] = [
        rule("pm.npm", "npm cache", "Tarballs npm keeps after install. Re-fetched on demand.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/.npm/_cacache"])
        },

        rule("pm.pnpm", "pnpm store", "Content-addressed package store.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/Library/pnpm/store", "~/.pnpm-store", "~/Library/Caches/pnpm"])
        },

        rule("pm.yarn", "Yarn cache", "Yarn's global package cache.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/Library/Caches/Yarn", "~/.yarn/cache"])
        },

        rule("pm.bun", "Bun install cache", "Bun's global module cache.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/.bun/install/cache"])
        },

        rule("pm.python", "Python package caches", "pip, uv and Poetry download caches.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/Library/Caches/pip", "~/.cache/pip", "~/.cache/uv",
                        "~/Library/Caches/uv", "~/Library/Caches/pypoetry"])
        },

        rule("pm.gradle", "Gradle build cache",
             "Downloaded dependencies and task outputs. Re-resolved on the next build.",
             group: "Package managers", tier: .safe,
             requiresQuit: ["studio", "idea"]) {
            Disco.live(["~/.gradle/caches"])
        },

        rule("pm.maven", "Maven repository",
             "Every jar Maven has ever resolved. Safe, but a full re-download.",
             group: "Package managers", tier: .review) {
            Disco.live(["~/.m2/repository"])
        },

        rule("pm.cargo", "Cargo registry cache",
             "Downloaded crate sources and archives. `cargo build` re-fetches them.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/.cargo/registry/cache", "~/.cargo/registry/src", "~/.cargo/git/checkouts"])
        },

        rule("pm.go", "Go build cache", "Compiled package objects.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/Library/Caches/go-build"])
        },

        rule("pm.gomod", "Go module cache", "Downloaded module sources.",
             group: "Package managers", tier: .review) {
            Disco.live(["~/go/pkg/mod/cache/download"])
        },

        rule("pm.cocoapods", "CocoaPods cache", "Downloaded pod specs and sources.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/Library/Caches/CocoaPods", "~/.cocoapods/repos/trunk"])
        },

        rule("pm.brewcache", "Homebrew download cache",
             "Bottles and source archives already installed.",
             group: "Package managers", tier: .safe) {
            Disco.live(["~/Library/Caches/Homebrew"])
        },

        rule("pm.brewcask", "Homebrew cask installers",
             "The .pkg/.dmg payload of casks that are already installed. Uninstall receipts are kept.",
             group: "Package managers", tier: .safe) {
            Disco.brewCaskInstallers()
        },

        rule("pm.brewcellar", "Superseded Homebrew versions",
             "Older formula versions left behind by upgrades — what `brew cleanup` removes.",
             group: "Package managers", tier: .review) {
            Disco.brewOldCellarVersions()
        },

        rule("pm.nvm", "Superseded Node runtimes",
             "nvm-installed Node versions that are neither current nor the default.",
             group: "Package managers", tier: .review) {
            Disco.oldNodeVersions()
        },
    ]

    // MARK: - SDKs & toolchains

    static let toolchains: [RuleDef] = [
        rule("tc.android.temp", "Android SDK partial downloads",
             "Interrupted SDK component downloads. The SDK Manager restarts them cleanly.",
             group: "SDKs", tier: .safe) {
            Disco.live(["~/Library/Android/sdk/.temp"])
        },

        rule("tc.arduino.staging", "Arduino installer archives",
             "Downloaded core and toolchain tarballs, already extracted into packages/.",
             group: "SDKs", tier: .safe) {
            Disco.live(["~/Library/Arduino15/staging"])
        },

        rule("tc.platformio", "PlatformIO cache", "Downloaded platform and framework archives.",
             group: "SDKs", tier: .safe) {
            Disco.live(["~/.platformio/.cache"])
        },

        rule("tc.hf", "Hugging Face Xet cache",
             "Chunk cache for the Xet transfer backend. Distinct from your downloaded models.",
             group: "AI toolchains", tier: .safe) {
            Disco.live(["~/.cache/huggingface/xet"])
        },

        rule("tc.playwright", "Superseded Playwright browsers",
             "Older Chromium/Firefox/WebKit builds. The newest build of each is kept.",
             group: "Testing", tier: .safe) {
            let dirs = Disco.children(of: "~/Library/Caches/ms-playwright")
            return Disco.allButNewest(dirs) { name in
                name.split(separator: "-").dropLast().joined(separator: "-")
            }
        },

        rule("tc.playwrightgo", "Playwright (Go) cache", "Browser binaries for the Go bindings.",
             group: "Testing", tier: .safe) {
            Disco.live(["~/Library/Caches/ms-playwright-go"])
        },

        rule("tc.electron", "Electron download cache",
             "Electron and electron-builder release archives.",
             group: "Testing", tier: .safe) {
            Disco.live(["~/Library/Caches/electron", "~/Library/Caches/electron-builder"])
        },

        rule("tc.dotslash", "dotslash cache", "Binaries dotslash fetched on demand.",
             group: "Testing", tier: .safe) {
            Disco.live(["~/Library/Caches/dotslash"])
        },
    ]

    // MARK: - Applications

    static let apps: [RuleDef] = [
        rule("app.updaters", "App updater downloads",
             "Installers auto-updaters left behind after applying an update.",
             group: "Applications", tier: .safe) {
            Disco.children(of: "~/Library/Application Support/Caches")
        },

        rule("app.jetbrains", "JetBrains caches & logs",
             "Index and log data for IntelliJ, PyCharm, DataGrip and friends.",
             group: "Applications", tier: .safe,
             requiresQuit: ["idea", "pycharm", "datagrip", "webstorm", "studio"]) {
            Disco.live(["~/Library/Caches/JetBrains", "~/Library/Logs/JetBrains"])
        },

        rule("app.vscode", "VS Code family caches",
             "Cached extension data and GPU caches for VS Code, Cursor and Windsurf.",
             group: "Applications", tier: .safe,
             requiresQuit: ["Code", "Cursor", "Windsurf"]) {
            var out: [String] = []
            for app in ["Code", "Code - Insiders", "Cursor", "Windsurf", "VSCodium"] {
                for sub in ["Cache", "CachedData", "Code Cache", "GPUCache",
                            "CachedExtensionVSIXs", "logs", "DawnGraphiteCache", "DawnWebGPUCache"] {
                    out.append("~/Library/Application Support/\(app)/\(sub)")
                }
            }
            return Disco.live(out)
        },

        rule("app.browsercache", "Browser HTTP caches",
             "Page and image caches. Browsers refill them as you browse.",
             group: "Applications", tier: .safe,
             requiresQuit: ["Google Chrome", "Safari", "Firefox", "Brave Browser", "Arc"]) {
            Disco.live(["~/Library/Caches/Google/Chrome", "~/Library/Caches/com.apple.Safari",
                        "~/Library/Caches/BraveSoftware", "~/Library/Caches/Firefox"])
        },

        rule("app.quicklook", "Quick Look thumbnails",
             "Finder preview thumbnails, rebuilt on demand.",
             group: "Applications", tier: .safe) {
            Disco.live(["~/Library/Caches/com.apple.QuickLook.thumbnailcache"])
        },

        rule("app.logs", "Logs older than 30 days",
             "Application log files nobody is going to read again.",
             group: "Applications", tier: .safe) {
            Disco.oldLogs(days: 30)
        },

        rule("app.trash", "Trash", "Items already in the Trash.",
             group: "Applications", tier: .safe) {
            Disco.children(of: "~/.Trash")
        },

        rule("app.orphans", "Data from uninstalled apps",
             "Application Support, container and cache folders with no matching installed app. Untouched for 90+ days.",
             group: "Applications", tier: .review,
             note: "Includes browser profiles (history, saved logins) if a browser was removed. Check the paths before cleaning.") {
            Disco.orphanedAppData()
        },
    ]

    // MARK: - Project build output

    static let projects: [RuleDef] = [
        rule("proj.node", "node_modules in dormant projects",
             "Dependency trees in projects untouched for a while. `npm install` restores them.",
             group: "Project build output", tier: .review, projectArtifact: true) {
            Disco.staleProjectDirs(named: ["node_modules"], requiringSibling: "package.json")
        },

        rule("proj.rust", "Rust target/ in dormant projects",
             "Compiled Rust artefacts next to a Cargo.toml. Often the largest thing on a dev machine.",
             group: "Project build output", tier: .review, projectArtifact: true) {
            Disco.staleProjectDirs(named: ["target"], requiringSibling: "Cargo.toml")
        },

        rule("proj.venv", "Python virtualenvs in dormant projects",
             "Environments with a pyvenv.cfg, untouched for a while.",
             group: "Project build output", tier: .review, projectArtifact: true) {
            Disco.staleProjectDirs(named: [".venv", "venv"], requiringSibling: nil)
                .filter { Disco.fm.fileExists(atPath: $0 + "/pyvenv.cfg") }
        },

        rule("proj.pods", "CocoaPods Pods/ in dormant projects",
             "Vendored pods next to a Podfile. `pod install` restores them.",
             group: "Project build output", tier: .review, projectArtifact: true) {
            Disco.staleProjectDirs(named: ["Pods"], requiringSibling: "Podfile")
        },

        rule("proj.web", "Web framework build output",
             ".next, .turbo, .nuxt, .svelte-kit and similar generated directories.",
             group: "Project build output", tier: .review, projectArtifact: true) {
            Disco.staleProjectDirs(named: [".next", ".turbo", ".parcel-cache", ".svelte-kit",
                                           ".nuxt", ".output"], requiringSibling: "package.json")
        },

        rule("proj.python", "Python bytecode & test caches",
             "__pycache__, .pytest_cache and .mypy_cache directories.",
             group: "Project build output", tier: .review, projectArtifact: true) {
            Disco.staleProjectDirs(named: ["__pycache__", ".pytest_cache", ".mypy_cache"])
        },

        rule("proj.dart", "Dart/Flutter build caches",
             ".dart_tool directories in dormant Flutter projects.",
             group: "Project build output", tier: .review, projectArtifact: true) {
            Disco.staleProjectDirs(named: [".dart_tool"], requiringSibling: "pubspec.yaml")
        },
    ]

    // MARK: - Heavyweights

    static let heavyweights: [RuleDef] = [
        rule("hw.docker", "Docker virtual disk",
             "The VM image holding every local image, container and volume.",
             group: "Virtual machines", tier: .caution,
             requiresQuit: ["Docker Desktop", "com.docker.backend"],
             note: "Deletes ALL local Docker images, containers and volumes. Docker Desktop creates a fresh disk on next launch.") {
            Disco.live(["~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"])
        },

        rule("hw.claudevm", "Claude Desktop agent VM",
             "Root filesystem image and simulator builds for Claude's local agent sandbox.",
             group: "Virtual machines", tier: .caution,
             requiresQuit: ["Claude"],
             note: "Re-downloaded automatically the next time you use the local agent.") {
            Disco.live(["~/Library/Application Support/Claude/vm_bundles",
                        "~/Library/Application Support/Claude/simulator-builds"])
        },

        rule("hw.avd", "Dormant Android emulators",
             "AVD disk images untouched for 90+ days. Recreatable from the Device Manager.",
             group: "Emulators", tier: .caution,
             requiresQuit: ["qemu-system-aarch64", "emulator"],
             note: "Anything installed inside the emulator — apps, accounts, saved state — goes with it.") {
            Disco.olderThan(90, Disco.children(of: "~/.android/avd").filter { $0.hasSuffix(".avd") })
        },

        rule("hw.sysimages", "Android system images",
             "Emulator OS images. Each API level is several gigabytes.",
             group: "Emulators", tier: .caution,
             note: "Only remove API levels you no longer target — re-downloading is slow.") {
            Disco.children(of: "~/Library/Android/sdk/system-images")
                .flatMap { Disco.children(of: $0) }
        },

        rule("hw.ollama", "Ollama models",
             "Locally pulled model weights.",
             group: "Local models", tier: .caution,
             requiresQuit: ["ollama"],
             note: "Each model must be re-pulled with `ollama pull`.") {
            Disco.live(["~/.ollama/models/blobs"])
        },

        rule("hw.lmstudio", "LM Studio models & runtimes",
             "Downloaded model weights and inference backends.",
             group: "Local models", tier: .caution,
             requiresQuit: ["LM Studio"],
             note: "Backends are re-downloaded on next launch; models must be re-fetched by hand.") {
            Disco.live(["~/.lmstudio/models", "~/.lmstudio/extensions/backends"])
        },

        rule("hw.hfmodels", "Hugging Face model hub",
             "Model and dataset weights pulled by transformers / datasets.",
             group: "Local models", tier: .caution,
             note: "Re-downloaded on next use, which can be many gigabytes.") {
            Disco.live(["~/.cache/huggingface/hub", "~/.cache/huggingface/datasets"])
        },

        rule("hw.transformerlab", "TransformerLab plugins",
             "Per-plugin Python environments (MLX trainers, servers, exporters).",
             group: "Local models", tier: .caution,
             note: "Reinstallable from inside TransformerLab.") {
            Disco.live(["~/.transformerlab/workspace/plugins"])
        },

        rule("hw.chromeai", "Chrome on-device AI model",
             "Gemini Nano weights Chrome downloaded for built-in AI features.",
             group: "Local models", tier: .caution,
             requiresQuit: ["Google Chrome"],
             note: "Chrome silently re-downloads this when a page uses the built-in AI APIs.") {
            Disco.live(["~/Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"])
        },
    ]
}
