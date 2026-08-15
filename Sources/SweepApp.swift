import SwiftUI

@main
struct SweepApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Sweep", id: "main") {
            ContentView()
                .environmentObject(model)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Rescan") { model.scan() }
                    .keyboardShortcut("r")
                    .disabled(model.isBusy)
                Divider()
                Button("Reveal Log in Finder") {
                    NSWorkspace.shared.selectFile(model.logPath, inFileViewerRootedAtPath: "")
                }
            }
        }

        Settings {
            SettingsPane()
        }
    }
}

struct SettingsPane: View {
    @AppStorage("projectStaleDays") private var staleDays = 60
    @State private var roots: [String] = Disco.projectRoots
    @State private var selection: String?

    var body: some View {
        Form {
            Section {
                Picker("Consider a project dormant after", selection: $staleDays) {
                    Text("14 days").tag(14)
                    Text("30 days").tag(30)
                    Text("60 days").tag(60)
                    Text("90 days").tag(90)
                    Text("180 days").tag(180)
                }
                Text("Build output is only offered for projects untouched this long.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Folders scanned for project build output") {
                List(selection: $selection) {
                    ForEach(roots, id: \.self) { r in
                        Text(Fmt.compactPath(r)).font(.system(size: 11, design: .monospaced))
                    }
                }
                .frame(height: 120)

                HStack {
                    Button("Add…") { addRoot() }
                    Button("Remove") {
                        if let s = selection {
                            roots.removeAll { $0 == s }
                            Disco.projectRoots = roots
                            selection = nil
                        }
                    }
                    .disabled(selection == nil)
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 340)
    }

    private func addRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !roots.contains(url.path) {
            roots.append(url.path)
        }
        Disco.projectRoots = roots
    }
}
