# Sweep

A macOS app that finds reclaimable disk space and removes it on your say-so.

Built after a manual cleanup of this Mac reclaimed 117 GB. Every category Sweep
knows about came out of that scan — but the rules resolve their paths live, so the
app stays correct as toolchains come and go.

```
./build.sh --install     # builds Sweep.app and copies it to /Applications
./build.sh               # build only, leaves Sweep.app in this folder
```

No Xcode project, no package manifest — `swiftc` compiles the sources directly.

## How it works

**Scan → review → clean.** Nothing is removed until you select it and confirm.

Three tiers, and the distinction is what a category costs you if you're wrong:

| Tier | Meaning | Default |
|---|---|---|
| **Safe** | Regenerable caches. A tool rebuilds them on next use. | Pre-selected |
| **Review** | Permanent, but a rebuild or re-download away. | Unselected |
| **Caution** | Large and consequential — VM disks, model weights, emulators. | Unselected, with a per-rule warning |

**Dry run** lists every path that would be removed, and deletes nothing.

Every removal is appended to `~/Library/Logs/Sweep.log`, so a surprise is always
traceable to the rule that caused it.

## What it looks for

53 rules across:

- **Xcode** — DerivedData, SwiftUI Previews, stale device symbol caches, simulators
  whose runtime was uninstalled, module caches
- **Package managers** — npm, pnpm, Yarn, Bun, pip/uv/Poetry, Gradle, Maven, Cargo,
  Go, CocoaPods, Homebrew (download cache, already-installed cask installers,
  superseded Cellar versions), superseded nvm runtimes
- **SDKs & toolchains** — Android SDK partial downloads, Arduino installer archives,
  PlatformIO, Hugging Face Xet chunk cache, superseded Playwright browsers, Electron
- **Applications** — auto-updater downloads, JetBrains and VS Code caches, browser
  HTTP caches, Quick Look thumbnails, logs older than 30 days, Trash, and data left
  behind by apps that are no longer installed
- **Project build output** — `node_modules`, Rust `target/`, virtualenvs, `Pods/`,
  `.next`/`.turbo`/`.nuxt`, `__pycache__`, `.dart_tool` in projects you haven't
  touched recently
- **Heavyweights** — Docker's VM disk, Claude Desktop's agent VM, Android emulators
  and system images, Ollama / LM Studio / Hugging Face model weights, TransformerLab
  plugins, Chrome's on-device AI model

## Safety

`Safety.approve` gates every path, regardless of which rule produced it. A rule with
a buggy discovery closure cannot destroy anything that matters.

- Deletion is confined to your home folder plus the Homebrew Caskroom and Cellar.
- Refuses the home folder itself, every visible top-level folder in it, and the
  container directories (`~/Library`, `~/Library/Application Support`, …).
- Refuses iCloud Drive, CloudStorage mirrors, Keychains, Mail, Messages, Photos,
  `~/.ssh`, `~/.gnupg`, `~/.aws`.
- Paths found inside project trees must match a known artefact name — a `find`
  mistake cannot sweep up `src/`.
- Never removes `.git`.
- Symlinks that resolve outside the allowed roots are refused.
- Paths are re-validated immediately before deletion, not just at scan time.

`Tools/safetytest` asserts all of this. It runs on every build; the build fails if
any assertion does.

**Apps that are running block their own rules.** Chrome running means its cache rows
are measured and shown, but cannot be selected — the row tells you what to quit.

## Nested artefacts

A `__pycache__` inside a virtualenv is not offered separately from the virtualenv.
Without that rule the same bytes get counted twice and the smaller deletion
accomplishes nothing.

## Orphaned app data

The riskiest heuristic in the app, so it is deliberately conservative:

- Spotlight is the authority on what's installed — an app outside `/Applications`
  still counts. Mistaking a live app for an uninstalled one is how a cleaner eats
  real data.
- Only folders over 20 MB, untouched for 90+ days.
- Never anything under `com.apple.*`, and never a name on the toolchain denylist
  (`node`, `cargo`, `gradle`, `docker`, … — homes that outlive any single `.app`).
- Lands in **Review**, unselected, carrying a warning that browser profiles hold
  history and saved logins.

## Settings

`⌘,` sets how long a project must sit untouched before its build output is offered
(default 60 days), and which folders get walked looking for it (default `~/Documents`,
`~/Downloads`, `~/Desktop`, `~/Developer`).

## Command line

The bundle ships a headless auditor that shares the app's exact source files:

```
/Applications/Sweep.app/Contents/MacOS/sweep-audit            # all tiers
/Applications/Sweep.app/Contents/MacOS/sweep-audit safe       # one tier
```

It prints what each rule would claim, the paths behind it, and anything `Safety`
refused. It never deletes.

## Layout

```
Sources/Shell.swift       process + du/find wrappers
Sources/Safety.swift      the guard rail
Sources/Models.swift      Tier, RuleDef, RuleState
Sources/Discovery.swift   path-finding primitives
Sources/Catalog.swift     the 53 rules
Sources/AppModel.swift    scan/clean engine + logging
Sources/ContentView.swift the interface
Sources/SweepApp.swift    entry point + settings
Tools/audit/              headless auditor
Tools/safetytest/         guard rail assertions
Tools/MakeIcon.swift      renders the app icon
```

## Adding a rule

One entry in `Catalog.swift`:

```swift
rule("pm.foo", "Foo cache", "What it is and what regenerates it.",
     group: "Package managers", tier: .safe) {
    Disco.live(["~/.foo/cache"])
}
```

`discover` returns candidate paths; sizing, safety, selection, cleaning and logging
are handled for you. Use `tier: .caution` with a `note:` for anything expensive to
rebuild, and `requiresQuit:` for anything an app holds open.
