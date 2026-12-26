import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct WineLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let launcher = Launcher()

    var body: some Scene {
        Window("Wine Launcher", id: "launcher") {
            LauncherView(launcher: launcher)
        }
        .defaultSize(width: 620, height: 520)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // SwiftPM launches an executable without an application bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct LauncherView: View {
    @Bindable var launcher: Launcher

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            creationRow
            bottleList
            launchRow
            HStack(spacing: 24) {
                Toggle("MTL HUD", isOn: $launcher.hud)
                Toggle("Dry Run", isOn: $launcher.dryRun)
                    .help("Oyunu açmadan komutu ve ortam değişkenlerini gösterir.")
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(launcher.activity == .running)
            outputPanel
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 450)
        .task { await launcher.reload() }
        .task(id: launcher.logRequest) { await launcher.loadLogs() }
    }

    private var creationRow: some View {
        HStack(spacing: 10) {
            TextField("Bottle adı", text: $launcher.name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await launcher.create() } }
            Picker("Renderer", selection: $launcher.renderer) {
                ForEach(["d3dmetal", "dxmt", "dxvk"], id: \.self) { Text($0) }
            }
            .labelsHidden()
            .frame(width: 120)
            Button("Bottle Oluştur") { Task { await launcher.create() } }
                .disabled(!launcher.canCreate)
        }
        .disabled(launcher.activity != nil)
    }

    private var bottleList: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Bottle listesi").font(.headline)
                Spacer()
                Button("Listeyi yenile", systemImage: "arrow.clockwise") {
                    Task { await launcher.reload() }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Listeyi yenile")
            }
            List(launcher.bottles, selection: $launcher.selection) { bottle in
                HStack {
                    Image(systemName: "cube").foregroundStyle(.secondary)
                    Text(bottle.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(bottle.renderer)
                        .font(.system(.caption, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.primary.opacity(0.08), in: Capsule())
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                if launcher.activity == .listing {
                    ProgressView().controlSize(.small)
                } else if launcher.bottles.isEmpty && launcher.errorMessage == nil {
                    Text("Henüz bottle yok.").foregroundStyle(.secondary)
                }
            }
        }
        .disabled(launcher.activity != nil)
    }

    private var launchRow: some View {
        HStack(spacing: 10) {
            Button(".exe Seç", systemImage: "folder", action: chooseExecutable)
            if let exe = launcher.exe {
                Text(exe.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(exe.path)
            }
            Spacer()
            if launcher.activity == .running {
                ProgressView().controlSize(.small)
            }
            Button("Oyunu Başlat", systemImage: "play.fill") {
                Task { await launcher.launch() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(launcher.exe == nil)
        }
        .disabled(launcher.selection == nil || launcher.activity != nil)
    }

    private func chooseExecutable() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]
        panel.prompt = "Seç"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.pathExtension.lowercased() == "exe" else {
            launcher.errorMessage = "Bir .exe dosyası seçin."
            return
        }
        launcher.exe = url
        launcher.errorMessage = nil
        launcher.requestLogs()
    }

    private var outputPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(launcher.preview == nil ? "Günlük" : "Dry Run").font(.headline)
                Spacer()
                Button("Günlüğü yenile", systemImage: "arrow.clockwise", action: launcher.requestLogs)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(launcher.selection == nil)
                    .help("Günlüğü yenile")
            }
            if let message = launcher.errorMessage ?? launcher.logError {
                Label(message, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .font(.callout)
                    .lineLimit(3)
                    .help(message)
            }
            ScrollView {
                Group {
                    if let preview = launcher.preview {
                        Text(preview.displayText)
                    } else if launcher.logs.isEmpty {
                        Text("Henüz günlük kaydı yok.").foregroundStyle(.secondary)
                    } else {
                        Text(launcher.logs)
                    }
                }
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .defaultScrollAnchor(launcher.preview == nil && !launcher.logs.isEmpty ? .bottom : .top)
            .frame(height: 96)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private extension Preview {
    var displayText: String {
        let arguments = command.map { $0.contains(" ") ? String(reflecting: $0) : $0 }
        let variables = env.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        return ([arguments.joined(separator: " ")] + variables).joined(separator: "\n")
    }
}
