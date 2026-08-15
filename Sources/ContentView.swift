import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var showingReport = false
    @State private var confirmingClean = false

    var body: some View {
        VStack(spacing: 0) {
            CapacityCard()
                .padding(16)

            Divider()

            if !model.hasScanned && !model.isScanning {
                WelcomePane()
            } else {
                resultsList
            }

            Divider()
            FooterBar(confirmingClean: $confirmingClean)
        }
        .frame(minWidth: 720, minHeight: 560)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $model.dryRun) {
                    Label("Dry run", systemImage: "eyeglasses")
                }
                .toggleStyle(.button)
                .help("List what would be removed without deleting anything")
                .disabled(model.isBusy)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.scan()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .disabled(model.isBusy)
            }
        }
        .overlay {
            if model.isBusy { BusyOverlay() }
        }
        .onChange(of: model.lastReport?.freed) { _, _ in
            if model.lastReport != nil { showingReport = true }
        }
        .sheet(isPresented: $showingReport) {
            if let report = model.lastReport { ReportSheet(report: report) }
        }
        .confirmationDialog(
            "Remove \(Fmt.bytes(model.selectedBytes))?",
            isPresented: $confirmingClean,
            titleVisibility: .visible
        ) {
            Button("Clean \(Fmt.bytes(model.selectedBytes))", role: .destructive) { model.clean() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(model.selectedCount) categories will be removed. Every path is written to ~/Library/Logs/Sweep.log.")
        }
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(Tier.allCases) { tier in
                    let rows = model.rules(in: tier)
                    if !rows.isEmpty {
                        TierSection(tier: tier, rows: rows)
                    }
                }
                if model.hasScanned && model.reclaimableBytes == 0 {
                    ContentUnavailableView(
                        "Nothing to reclaim",
                        systemImage: "sparkles",
                        description: Text("Every category Sweep knows about is already clean.")
                    )
                    .padding(.top, 40)
                }
            }
            .padding(16)
        }
    }
}

// MARK: - Capacity

struct CapacityCard: View {
    @EnvironmentObject var model: AppModel

    private var usedFraction: Double {
        guard model.volumeTotal > 0 else { return 0 }
        return Double(model.volumeTotal - model.volumeFree) / Double(model.volumeTotal)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Fmt.bytes(model.volumeFree))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                Text("free of \(Fmt.bytes(model.volumeTotal))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 170, alignment: .leading)

            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule()
                            .fill(usedFraction > 0.9 ? Color.orange.gradient : Color.accentColor.gradient)
                            .frame(width: max(4, geo.size.width * usedFraction))
                    }
                }
                .frame(height: 10)

                HStack(spacing: 18) {
                    Stat(label: "Reclaimable", value: model.reclaimableBytes, tint: .secondary)
                    Stat(label: "Selected", value: model.selectedBytes, tint: .accentColor)
                    Spacer()
                    Text("\(Int(usedFraction * 100))% used")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(18)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }

    struct Stat: View {
        let label: String
        let value: Int64
        let tint: Color
        var body: some View {
            HStack(spacing: 6) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(Fmt.bytes(value))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .contentTransition(.numericText())
            }
        }
    }
}

// MARK: - Sections

struct TierSection: View {
    @EnvironmentObject var model: AppModel
    let tier: Tier
    let rows: [RuleState]

    private var allSelected: Bool {
        let actionable = rows.filter(\.isActionable)
        return !actionable.isEmpty && actionable.allSatisfy(\.selected)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: tier.symbol)
                    .foregroundStyle(tier.tint)
                Text(tier.title)
                    .font(.headline)
                Text(Fmt.bytes(model.tierBytes(tier)))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button(allSelected ? "Deselect all" : "Select all") {
                    model.setSelection(tier: tier, to: !allSelected)
                }
                .buttonStyle(.link)
                .font(.caption)
                .disabled(model.isBusy)
            }

            Text(tier.blurb)
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { Divider().padding(.leading, 34) }
                    RuleRow(row: row)
                }
            }
            .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

struct RuleRow: View {
    @EnvironmentObject var model: AppModel
    let row: RuleState

    private var isExpanded: Bool { model.expanded.contains(row.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { row.selected },
                    set: { _ in model.toggle(row.id) }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(!row.isActionable || model.isBusy)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(row.def.name).font(.body.weight(.medium))
                        if row.cleaned && row.freed > 0 {
                            Label(Fmt.bytes(row.freed), systemImage: "checkmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.green)
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    Text(row.def.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let blocked = row.blockedBy {
                        Label("Quit \(blocked) to include this", systemImage: "hand.raised.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    if let note = row.def.note {
                        Label(note, systemImage: "exclamationmark.triangle")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 12)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(Fmt.bytes(row.bytes))
                        .font(.body.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(row.bytes > 0 ? .primary : .secondary)
                    if !row.paths.isEmpty {
                        Button {
                            if isExpanded { model.expanded.remove(row.id) }
                            else { model.expanded.insert(row.id) }
                        } label: {
                            HStack(spacing: 3) {
                                Text("\(row.paths.count) path\(row.paths.count == 1 ? "" : "s")")
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            }
                            .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 90, alignment: .trailing)
            }

            if isExpanded {
                PathList(paths: row.paths)
                    .padding(.leading, 34)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct PathList: View {
    let paths: [String]
    private let limit = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(paths.prefix(limit), id: \.self) { p in
                HStack(spacing: 6) {
                    Text(Fmt.compactPath(p))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button {
                        NSWorkspace.shared.selectFile(p, inFileViewerRootedAtPath: "")
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                    .help("Reveal in Finder")
                }
            }
            if paths.count > limit {
                Text("+ \(paths.count - limit) more")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Chrome

struct WelcomePane: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor.gradient)
            Text("Find reclaimable space")
                .font(.title2.weight(.semibold))
            Text("Sweep checks \(Catalog.all.count) categories — build caches, package managers,\nsimulators, dormant project artefacts and leftovers from removed apps.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                model.scan()
            } label: {
                Text("Scan").frame(width: 90)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FooterBar: View {
    @EnvironmentObject var model: AppModel
    @Binding var confirmingClean: Bool

    var body: some View {
        HStack(spacing: 12) {
            if model.selectedCount > 0 {
                Text("\(model.selectedCount) selected")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if model.hasScanned {
                Text("Nothing selected")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                NSWorkspace.shared.selectFile(model.logPath, inFileViewerRootedAtPath: "")
            } label: {
                Label("Log", systemImage: "doc.text")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Reveal ~/Library/Logs/Sweep.log")

            Button {
                if model.dryRun { model.clean() } else { confirmingClean = true }
            } label: {
                Text(model.dryRun
                     ? "Preview \(Fmt.bytes(model.selectedBytes))"
                     : "Clean \(Fmt.bytes(model.selectedBytes))")
                    .frame(minWidth: 130)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(model.dryRun ? .accentColor : .red)
            .disabled(model.selectedCount == 0 || model.isBusy)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct BusyOverlay: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            VStack(spacing: 14) {
                ProgressView(value: model.progress)
                    .progressViewStyle(.linear)
                    .frame(width: 260)
                Text(model.isScanning ? "Measuring…" : (model.dryRun ? "Previewing…" : "Cleaning…"))
                    .font(.headline)
                Text(model.activity.isEmpty ? " " : model.activity)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .shadow(radius: 20)
        }
        .ignoresSafeArea()
    }
}

struct ReportSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let report: AppModel.CleanReport

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: report.dryRun ? "eyeglasses" : "checkmark.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(report.dryRun ? Color.accentColor : .green)

            Text(report.dryRun ? "Dry run complete" : "Cleaned")
                .font(.title2.weight(.semibold))

            Text(report.dryRun
                 ? "\(Fmt.bytes(report.freed)) across \(report.items) paths would be removed."
                 : "Freed \(Fmt.bytes(report.freed)) across \(report.items) paths.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !report.dryRun {
                Text("\(Fmt.bytes(model.volumeFree)) now free")
                    .font(.callout.weight(.medium))
            }

            if !report.failures.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(report.failures.count) path\(report.failures.count == 1 ? "" : "s") could not be removed",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                    ForEach(report.failures.prefix(5), id: \.self) { f in
                        Text(Fmt.compactPath(f))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: 360, alignment: .leading)
            }

            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(30)
        .frame(width: 420)
    }
}
