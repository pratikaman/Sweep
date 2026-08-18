# Sweep

A macOS app that finds reclaimable disk space and removes it on your say-so.

Built after a manual cleanup of one Mac reclaimed 117 GB. Every category Sweep knows
about came out of that scan — but the rules resolve their paths live, so the app stays
correct as toolchains come and go.

**Nothing is deleted until you select it and confirm.** There is a dry run that lists
every path and removes none of them, a guard rail that vetoes any path a rule shouldn't
have produced, and a log of every removal.

---

## Requirements

- macOS 14 (Sonoma) or later, Apple Silicon or Intel
- Xcode Command Line Tools, for `swiftc` — `xcode-select --install` if you don't have them

There is no Xcode project and no package manifest. `swiftc` compiles the sources directly.

## Install

```bash
git clone https://github.com/pratikaman/Sweep.git
cd Sweep
./build.sh --install     # builds Sweep.app and copies it to /Applications
```

Or `./build.sh` on its own to build without installing — `Sweep.app` is left in the
repo folder and can be run from there.

The build runs the safety assertions first and aborts if any of them fail, then compiles
the app, renders the icon, builds the `sweep-audit` CLI into the bundle, and ad-hoc signs
the result. It takes well under a minute.

Because the signature is ad-hoc rather than from a Developer ID, macOS treats Sweep as
unidentified software. Launching it from a local build is fine; if you ever move the
bundle between machines, right-click → **Open** the first time, or clear the quarantine
flag with `xattr -dr com.apple.quarantine /Applications/Sweep.app`.

### Permissions on first run

Sweep asks for nothing up front, so macOS prompts as it goes:

- The project scan walks `~/Desktop`, `~/Documents` and `~/Downloads` by default, all of
  which are protected. Expect consent prompts the first time you scan. Decline them and
  those rules simply find nothing — everything else still works.
- The Trash and Safari's cache sit behind **Full Disk Access**. If those rows read `0 B`
  when you know they aren't empty, grant it in System Settings → Privacy & Security →
  Full Disk Access.
- An ad-hoc signature changes whenever the binary does, so a rebuild can re-trigger these
  prompts.

## Using it

**Scan → review → clean.**

1. Open Sweep and let the scan finish. It measures every rule; nothing is touched.
2. Work down the list. Safe rows arrive pre-selected; Review and Caution rows do not.
3. Leave **Dry run** on for the first pass. The button becomes *Preview* and writes the
   full list of paths to the log without deleting anything.
4. Turn Dry run off and clean. A confirmation sheet names the count first.

`⌘R` rescans. The Rescan and *Reveal Log in Finder* items also live in the app menu.

### The three tiers

The distinction is what a category costs you if you're wrong.

| Tier | Meaning | Default | Rules |
|---|---|---|---|
| **Safe** | Regenerable caches. A tool rebuilds them on next use. | Pre-selected | 32 |
| **Review** | Permanent, but a rebuild or re-download away. | Unselected | 12 |
| **Caution** | Large and consequential — VM disks, model weights, emulators. | Unselected, each with its own warning | 9 |

### Rows you can't select

An app that is running blocks its own rules. Chrome running means its cache rows are
still measured and shown, but can't be selected — the row tells you what to quit. This
covers Xcode, Simulator, the JetBrains IDEs, the VS Code family, the browsers, Docker
Desktop, Claude Desktop, the Android emulator, Ollama and LM Studio.

### The log

Every removal is appended to `~/Library/Logs/Sweep.log`, dry runs included and marked as
such. A surprise is always traceable to the rule that caused it.

## What it looks for

53 rules, in the same groups the app shows:

| Group | Rules | Examples |
|---|---|---|
| **Xcode** | 6 | DerivedData, SwiftUI Previews, stale device symbol caches, simulators whose runtime was uninstalled, module and SDK caches |
| **Package managers** | 15 | npm, pnpm, Yarn, Bun, pip/uv/Poetry, Gradle, Maven, Cargo, Go build and module caches, CocoaPods, Homebrew (downloads, already-installed cask installers, superseded Cellar versions), superseded nvm runtimes |
| **SDKs** | 3 | Android SDK partial downloads, Arduino installer archives, PlatformIO |
| **Testing** | 4 | Superseded Playwright browsers, Playwright for Go, Electron downloads, dotslash |
| **AI toolchains** | 1 | Hugging Face Xet chunk cache |
| **Applications** | 8 | Auto-updater downloads, JetBrains and VS Code caches, browser HTTP caches, Quick Look thumbnails, logs older than 30 days, Trash, and data left behind by apps that are no longer installed |
| **Project build output** | 7 | `node_modules`, Rust `target/`, virtualenvs, `Pods/`, `.next`/`.turbo`/`.nuxt`, `__pycache__`, `.dart_tool` — only in projects you haven't touched recently |
| **Virtual machines** | 2 | Docker's VM disk, Claude Desktop's agent VM |
| **Emulators** | 2 | Dormant Android emulators, Android system images |
| **Local models** | 5 | Ollama, LM Studio, the Hugging Face model hub, TransformerLab plugins, Chrome's on-device AI model |

### Nested artefacts

A `__pycache__` inside a virtualenv is not offered separately from the virtualenv.
Without that rule the same bytes get counted twice and the smaller deletion accomplishes
nothing.

### Orphaned app data

The riskiest heuristic in the app, so it is deliberately conservative:

- Spotlight is the authority on what's installed — an app outside `/Applications` still
  counts. Mistaking a live app for an uninstalled one is how a cleaner eats real data.
- Only folders over 20 MB, untouched for 90+ days.
- Never anything under `com.apple.*`, and never a name on the toolchain denylist
  (`node`, `cargo`, `gradle`, `docker`, … — homes that outlive any single `.app`).
- Lands in **Review**, unselected, carrying a warning that browser profiles hold history
  and saved logins.

## Safety

`Safety.approve` gates every path, regardless of which rule produced it. A rule with a
buggy discovery closure cannot destroy anything that matters.

- Deletion is confined to your home folder plus the Homebrew Caskroom and Cellar
  (`/opt/homebrew` and `/usr/local`).
- Refuses the home folder itself, every visible top-level folder in it, and the container
  directories (`~/Library`, `~/Library/Application Support`, `~/.config`, …).
- Refuses iCloud Drive, CloudStorage mirrors, Keychains, Mail, Messages, Photos,
  `~/Pictures`, `~/.ssh`, `~/.gnupg`, `~/.aws`.
- Paths found inside project trees must match a known artefact name — a `find` mistake
  cannot sweep up `src/`.
- Never removes `.git`.
- Symlinks that resolve outside the allowed roots are refused.
- Paths are re-validated immediately before deletion, not just at scan time.

`Tools/safetytest` asserts all of this. It runs on every build and the build fails if any
assertion does, so you cannot ship a binary whose guard rail is broken.

## Settings

`⌘,` sets:

- **How long a project must sit untouched** before its build output is offered — 14, 30,
  60 (default), 90 or 180 days.
- **Which folders get walked** looking for that build output. Defaults to `~/Documents`,
  `~/Downloads`, `~/Desktop` and `~/Developer`; add or remove any.

## Command line

The bundle ships a headless auditor built from the app's exact source files:

```bash
/Applications/Sweep.app/Contents/MacOS/sweep-audit            # all tiers
/Applications/Sweep.app/Contents/MacOS/sweep-audit safe       # one tier: safe|review|caution
```

It prints what each rule would claim, the paths behind it, a per-tier and grand total, and
anything `Safety` refused. **It never deletes** — there is no flag that makes it.

Useful for a scripted before/after, or for seeing why a rule is claiming a path you didn't
expect.

## Troubleshooting

**A row shows 0 B but I know the folder is big.** Either macOS refused Sweep access to it
(see *Permissions* above) or `Safety` rejected the path. `sweep-audit` prints every
refusal with its reason.

**A row is greyed out.** An app that holds those files open is running. The row names it.

**The scan is slow.** The project-build-output rules walk your scan roots with `find`. Trim
the root list in Settings if one of them is enormous.

**I cleaned something I wanted.** Check `~/Library/Logs/Sweep.log` for the exact paths and
the rule that produced them. Sweep deletes rather than moving to Trash, so recovery means a
rebuild, a re-download, or a backup.

## Uninstall

```bash
rm -rf /Applications/Sweep.app
defaults delete com.pratikaman.sweep      # settings
rm ~/Library/Logs/Sweep.log               # log, if you want it gone
```

Sweep installs nothing else — no helper tool, no launch agent, no login item.

---

## Layout

```
Sources/Shell.swift        process + du/find wrappers
Sources/Safety.swift       the guard rail
Sources/Models.swift       Tier, RuleDef, RuleState
Sources/Discovery.swift    path-finding primitives
Sources/Catalog.swift      the 53 rules
Sources/AppModel.swift     scan/clean engine + logging
Sources/ContentView.swift  the interface
Sources/SweepApp.swift     entry point + settings
Tools/audit/               headless auditor
Tools/safetytest/          guard rail assertions
Tools/MakeIcon.swift       renders the app icon
```

Around 2,000 lines of Swift, no third-party dependencies.

## Adding a rule

One entry in `Catalog.swift`:

```swift
rule("pm.foo", "Foo cache", "What it is and what regenerates it.",
     group: "Package managers", tier: .safe) {
    Disco.live(["~/.foo/cache"])
}
```

`discover` returns candidate paths; sizing, safety, selection, cleaning and logging are
handled for you. Use `tier: .caution` with a `note:` for anything expensive to rebuild, and
`requiresQuit:` for anything an app holds open. Anything found by walking a project tree
needs `projectArtifact: true`, and its basename must be in `Safety.projectArtifactNames`.

Then rebuild — `./build.sh` runs the safety assertions before it compiles — and check the
rule with `sweep-audit` before trusting it with a real clean.
