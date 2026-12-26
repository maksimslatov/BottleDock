import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct WineLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let launcher = Launcher()

    var body: some Scene {
        Window("BottleDock", id: "launcher") {
            LauncherView(launcher: launcher)
        }
        .defaultSize(width: 660, height: 600)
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
        VStack(alignment: .leading, spacing: 12) {
            creationRow
            bottleList
            dependencyRow
            launchRow
            HStack(spacing: 24) {
                Toggle("MTL HUD", isOn: $launcher.hud)
                Toggle("Dry Run", isOn: $launcher.dryRun)
                    .help("Oyunu başlatmadan veya bağımlılık yüklemeden işlem planını gösterir.")
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(launcher.activity == .running || launcher.activity == .dependencies(.install))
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

    private var dependencyRow: some View {
        HStack(spacing: 10) {
            Button("Bağımlılıkları Denetle") {
                Task { await launcher.dependencies(.recommend) }
            }
            .help("Seçili bottle için önerilen profili gösterir.")
            Button(launcher.dryRun ? "Planı Göster" : "Eksikleri İndir ve Yükle") {
                Task { await launcher.dependencies(.install) }
            }
            .help(launcher.dryRun ? "Kurulum planını gösterir." : "Eksik paketleri indirir, SHA-256 ile doğrular ve kurar.")
            Menu("Mac desteği") {
                Link("Rosetta kurulumu", destination: URL(string: "https://support.apple.com/102527")!)
                Link("GStreamer indirme", destination: URL(string: "https://gstreamer.freedesktop.org/download/")!)
                Link("D3DMetal ve lisans", destination: URL(string: "https://github.com/Gcenx/game-porting-toolkit/releases/tag/Game-Porting-Toolkit-3.0-3")!)
            }
            .fixedSize()
            if case .dependencies = launcher.activity {
                ProgressView().controlSize(.small)
            }
        }
        .disabled(launcher.selection == nil || launcher.activity != nil)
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

    private var panelTitle: String {
        switch launcher.activity {
        case .dependencies(.recommend): "Profil belirleniyor…"
        case .dependencies(.install): launcher.dryRun ? "Kurulum planı hazırlanıyor…" : "Paketler indiriliyor, doğrulanıyor ve kuruluyor…"
        default: launcher.dependencyResult?.title ?? (launcher.preview == nil ? "Günlük" : "Dry Run")
        }
    }

    private var outputPanel: some View {
        let result = launcher.dependencyResult
        let showingLogs = result == nil && launcher.preview == nil
        let message = launcher.errorMessage ?? (showingLogs ? launcher.logError : nil)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(panelTitle).font(.headline)
                Spacer()
                Button("Günlüğü yenile", systemImage: "arrow.clockwise", action: launcher.requestLogs)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(launcher.selection == nil)
                    .help("Günlüğü yenile")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if let message {
                        Label(message, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                            .font(.callout)
                    }
                    if let result {
                        Text(result.displayText)
                    } else if let preview = launcher.preview {
                        Text(preview.displayText)
                    } else if !launcher.logs.isEmpty {
                        Text(launcher.logs)
                    } else if message == nil {
                        Text("Henüz günlük kaydı yok.").foregroundStyle(.secondary)
                    }
                }
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .defaultScrollAnchor(showingLogs && message == nil && !launcher.logs.isEmpty ? .bottom : .top)
            .id(showingLogs && message == nil)
            .frame(height: 155)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

extension DependencyResult {
    var title: String {
        switch self {
        case .recommendation: "Önerilen profil"
        case .dryRun: "Dry Run · Kurulum planı"
        case .installed: "Bağımlılıklar"
        }
    }

    var displayText: String {
        switch self {
        case .recommendation(let info):
            return "\(info.bottle.name) · \(info.bottle.renderer) · \(info.profile)\n"
                + "Windows · " + info.recommended.joined(separator: ", ") + "\n"
                + info.hostDependencies.map { item in
                    let status = item.installed ? "Hazır" : (item.required ? "Eksik" : "İsteğe bağlı")
                    return "\(status) · \(item.name)" + (item.installed ? "" : " · \(item.action)")
                }.joined(separator: "\n")
                + (info.downloads.isEmpty ? "" : "\nİndirilecek · " + info.downloads.map(\.dependency).joined(separator: ", "))
        case .dryRun(let preview):
            var lines = (preview.downloads ?? []).map {
                "İndir · \($0.dependency) · \($0.url.host ?? "")"
            }
            if !preview.missing.isEmpty {
                lines.append("Eksik bağımlılıklar · " + preview.missing.joined(separator: ", "))
            }
            if !preview.missingHost.isEmpty {
                lines.append("Sistemde eksik · " + preview.missingHost.joined(separator: ", "))
            }
            for step in preview.plan {
                if let command = step.command {
                    lines.append("\(step.dependency) · \(displayCommand(command))")
                } else if let source = step.source, let target = step.target {
                    lines.append("\(step.dependency) · \(source) → \(target)")
                }
            }
            return lines.isEmpty ? "Eksik bağımlılık yok." : lines.joined(separator: "\n")
        case .installed(let names):
            return names.isEmpty ? "Eksik bağımlılık yok." : "Yüklendi · " + names.joined(separator: ", ")
        }
    }
}

private func displayCommand(_ arguments: [String]) -> String {
    arguments.map { $0.contains(" ") ? String(reflecting: $0) : $0 }.joined(separator: " ")
}

private extension Preview {
    var displayText: String {
        let variables = env.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        return ([displayCommand(command)] + variables).joined(separator: "\n")
    }
}
