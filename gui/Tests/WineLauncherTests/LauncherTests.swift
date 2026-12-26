import Foundation
import Testing
@testable import WineLauncher

private let executable = Runner.project.root.appending(path: "engine/runner")
private let hasRunner = FileManager.default.isExecutableFile(atPath: executable.path)

@MainActor
struct LauncherTests {
    private func makeRoot() throws -> URL {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../.build/\(UUID())").standardizedFileURL
        try FileManager.default.createDirectory(at: root.appending(path: "engine"), withIntermediateDirectories: true)
        return root
    }

    private func writeRunner(_ text: String, at root: URL) throws {
        let script = root.appending(path: "engine/runner")
        try text.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    }

    @Test(.timeLimit(.minutes(1)))
    func processExitAndLaunchFailure() async throws {
        let files = FileManager.default
        let root = try makeRoot()
        let script = root.appending(path: "engine/runner")
        defer { try? files.removeItem(at: root) }
        let runner = Runner(root: root)
        try writeRunner("""
        #!/bin/sh
        /bin/dd if=/dev/zero bs=65536 count=2 >&2
        echo '{"ok":true,"bottles":[]}'
        """, at: root)
        for _ in 0..<5 {
            let bottles = try await runner.list()
            #expect(bottles.isEmpty)
        }

        try "#!/nonexistent/interpreter\n".write(to: script, atomically: false, encoding: .utf8)
        #expect(files.isExecutableFile(atPath: script.path))
        await #expect(throws: (any Error).self) { try await runner.list() }
    }

    @Test(.timeLimit(.minutes(1)))
    func previewAndInstall() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeRunner("""
        #!/bin/sh
        set -eu
        test "$1" = deps-install && test "$2" = --bottle && test "$3" = 'Oyun 3' || exit 2
        test "$4" = --preset && test "$5" = recommended || exit 2
        if [ "$#" -eq 6 ] && [ "$6" = --dry-run ]; then
            echo '{"ok":true,"dry_run":true,"missing":["dxmt"],"missing_host":["wine"],"plan":[
                {"dependency":"wine","command":["wine","wineboot","-i"]},
                {"dependency":"dxmt","source":"Cache/dxgi.dll","target":"windows/dxgi.dll"}]}'
        else
            test "$#" -eq 5
            /bin/dd if=/dev/zero bs=65536 count=2 >&2
            /bin/sleep 0.4
            echo '{"ok":true,"dry_run":false,"installed":["dxmt"]}'
        fi
        """, at: root)
        let launcher = Launcher(runner: Runner(root: root))
        await launcher.dependencies(.install)
        #expect(launcher.errorMessage == nil)
        #expect(launcher.dependencyResult == nil)
        launcher.selection = "Oyun 3"
        launcher.dryRun = true
        let before = launcher.logRequest
        await launcher.dependencies(.install)
        let plan = try #require(launcher.dependencyResult)
        #expect(plan.title.contains("Dry Run"))
        #expect(plan.displayText.contains("wine wineboot -i"))
        #expect(plan.displayText.contains("Cache/dxgi.dll → windows/dxgi.dll"))
        #expect(launcher.logRequest == before)

        launcher.dryRun = false
        #expect(launcher.dependencyResult == nil)
        let installation = Task { await launcher.dependencies(.install) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(launcher.activity == .dependencies(.install))
        await launcher.dependencies(.recommend)
        #expect(launcher.errorMessage == nil)
        await installation.value
        #expect(launcher.activity == nil)
        #expect(launcher.dependencyResult?.displayText.contains("dxmt") == true)
        #expect(launcher.logRequest != before)
        launcher.selection = nil
        #expect(launcher.dependencyResult == nil)
        #expect(DependencyResult.installed([]).displayText == "Eksik bağımlılık yok.")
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
        let root = try makeRoot()
        defer { try? files.removeItem(at: root) }
        try files.copyItem(at: executable, to: root.appending(path: "engine/cli"))
        try writeRunner("""
        #!/bin/sh
        export WINE_LAUNCHER_DEPS_CACHE="$PWD/Empty Cache"
        exec ./engine/cli "$@"
        """, at: root)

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
        await launcher.dependencies(.recommend)
        let profile = try #require(launcher.dependencyResult)
        #expect(profile.displayText.contains(selected))
        #expect(profile.displayText.contains("default-dxvk"))
        #expect(profile.displayText.contains("vcredist"))
        launcher.dryRun = true
        await launcher.dependencies(.install)
        #expect(launcher.errorMessage == nil)
        let downloadPlan = try #require(launcher.dependencyResult)
        #expect(downloadPlan.displayText.contains("İndir · vcredist · download.visualstudio.microsoft.com"))
        #expect(downloadPlan.displayText.contains("İndir · dxvk · github.com"))
        #expect(downloadPlan.displayText.contains("dxvk/d3d8.dll"))
        #expect(profile.displayText.contains("wine"))
        #expect(!files.fileExists(atPath: root.appending(path: "Empty Cache").path))
        #expect(!files.fileExists(atPath: root.appending(path: "logs").path))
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
