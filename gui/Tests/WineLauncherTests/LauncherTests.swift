import Foundation
import Testing
@testable import WineLauncher

private let executable = Runner.project.root.appending(path: "engine/runner")
private let hasRunner = FileManager.default.isExecutableFile(atPath: executable.path)

@MainActor
struct LauncherTests {
    @Test(.timeLimit(.minutes(1)))
    func processExitAndLaunchFailure() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        let script = root.appending(path: "engine/runner")
        try files.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let runner = Runner(root: root)
        try """
        #!/bin/sh
        /bin/dd if=/dev/zero bs=65536 count=2 >&2
        echo '{"ok":true,"bottles":[]}'
        """.write(to: script, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        for _ in 0..<5 {
            let bottles = try await runner.list()
            #expect(bottles.isEmpty)
        }

        try "#!/nonexistent/interpreter\n".write(to: script, atomically: false, encoding: .utf8)
        #expect(files.isExecutableFile(atPath: script.path))
        await #expect(throws: (any Error).self) { try await runner.list() }
    }

    @Test func missingRunner() async {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let launcher = Launcher(runner: Runner(root: root))
        await launcher.reload()
        #expect(launcher.errorMessage?.contains("engine/runner") == true)
        #expect(launcher.activity == nil)
        #expect(!launcher.canCreate)
    }

    @Test(.timeLimit(.minutes(1)), .enabled(if: hasRunner, "WINE_LAUNCHER_ROOT ile engine çalışma dizinini belirtin."))
    func runnerWorkflow() async throws {
        let files = FileManager.default
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../.build/\(UUID())").standardizedFileURL
        try files.createDirectory(at: root.appending(path: "engine"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try files.copyItem(at: executable, to: root.appending(path: "engine/runner"))

        let launcher = Launcher(runner: Runner(root: root))
        await launcher.reload()
        #expect(launcher.bottles.isEmpty)
        #expect(launcher.selection == nil)
        for renderer in ["d3dmetal", "dxmt", "dxvk"] {
            let name = "Çağ 3 \(renderer)"
            launcher.name = name
            launcher.renderer = renderer
            await launcher.create()
            #expect(launcher.errorMessage == nil)
            #expect(launcher.selection == name)
            #expect(launcher.bottles.first { $0.name == name }?.renderer == renderer)
        }
        #expect(launcher.bottles.count == 3)
        let selected = try #require(launcher.selection)
        launcher.name = selected
        await launcher.create()
        #expect(launcher.errorMessage?.contains("zaten var") == true)
        #expect(launcher.selection == selected)

        let exe = root.appending(path: "Şehir $(test) 1.EXE")
        launcher.exe = exe
        launcher.dryRun = true
        for hud in [true, false] {
            launcher.hud = hud
            await launcher.launch()
            let preview = try #require(launcher.preview)
            #expect(preview.command.last == exe.path)
            #expect(preview.env["MTL_HUD_ENABLED"] == (hud ? "1" : "0"))
            #expect(preview.env["WINEPREFIX"]?.hasSuffix("/\(selected)") == true)
        }

        // A missing executable exercises real run errors without starting Wine.
        launcher.dryRun = false
        await launcher.launch()
        #expect(launcher.preview == nil)
        #expect(launcher.errorMessage?.contains("Dosya bulunamadı") == true)
        let logs = root.appending(path: "logs")
        try files.createDirectory(at: logs, withIntermediateDirectories: false)
        let text = String(repeating: "A", count: 65_000) + "\nSon satır"
        try text.write(to: logs.appending(path: "\(selected).log"), atomically: true, encoding: .utf8)
        await launcher.loadLogs()
        #expect(launcher.logs == text)
        #expect(launcher.errorMessage != nil)

        launcher.selection = launcher.bottles.first?.name
        #expect(launcher.exe == nil)
        #expect(launcher.errorMessage == nil)
        await launcher.loadLogs()
        #expect(launcher.logs.isEmpty)
        #expect(launcher.logError == nil)
    }
}
