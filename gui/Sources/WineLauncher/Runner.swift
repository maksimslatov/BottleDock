import Foundation

struct Bottle: Decodable, Identifiable, Sendable {
    let name: String
    let renderer: String
    var id: String { name }
}

struct Preview: Decodable, Sendable {
    let command: [String]
    let env: [String: String]
}

struct HostComponent: Decodable, Sendable {
    let name: String
    let installed: Bool
    let required: Bool
    let action: String
}

struct Download: Decodable, Sendable {
    let dependency: String
    let url: URL
}

struct DependencyProfile: Decodable, Sendable {
    let profile: String
    let bottle: Bottle
    let recommended: [String]
    let hostDependencies: [HostComponent]
    let downloads: [Download]
}

struct DependencyPlan: Decodable, Sendable {
    struct Step: Decodable, Sendable {
        let dependency: String
        let command: [String]?
        let source: String?
        let target: String?
    }

    let missing: [String]
    let missingHost: [String]
    let downloads: [Download]?
    let plan: [Step]
}

enum DependencyResult: Sendable {
    case recommendation(DependencyProfile)
    case dryRun(DependencyPlan)
    case installed([String])
}

struct Runner: Sendable {
    let root: URL

    static var project: Runner {
        // A separate engine worktree can be used before the two branches merge.
        if let path = ProcessInfo.processInfo.environment["WINE_LAUNCHER_ROOT"] {
            return Runner(root: URL(fileURLWithPath: path, isDirectory: true))
        }
        #if DEBUG
        let sourceDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        return Runner(root: sourceDirectory.appending(path: "../../..").standardizedFileURL)
        #else
        // Release builds must not embed the developer's source directory.
        return Runner(root: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        #endif
    }

    func list() async throws -> [Bottle] {
        struct Listing: Decodable { let bottles: [Bottle] }
        return try await call(["list", "--json"], as: Listing.self).bottles
    }

    func create(name: String, renderer: String) async throws -> Bottle {
        struct Created: Decodable { let bottle: Bottle }
        return try await call(["create", "--name", name, "--renderer", renderer], as: Created.self).bottle
    }

    func run(bottle: String, exe: URL, hud: Bool, dryRun: Bool) async throws -> Preview? {
        var args = ["run", "--bottle", bottle, "--exe", exe.path]
        if hud { args.append("--hud") }
        if dryRun {
            args.append("--dry-run")
            return try await call(args, as: Preview.self)
        }
        _ = try await call(args, as: Status.self)
        return nil
    }

    func logs(bottle: String) async throws -> String {
        struct Output: Decodable { let logs: String }
        return try await call(["logs", "--bottle", bottle], as: Output.self).logs
    }

    func recommendDependencies(bottle: String) async throws -> DependencyResult {
        let args = ["deps-recommend", "--bottle", bottle]
        return .recommendation(try await call(args, as: DependencyProfile.self))
    }

    func installDependencies(bottle: String, dryRun: Bool) async throws -> DependencyResult {
        let args = ["deps-install", "--bottle", bottle, "--preset", "recommended"]
        if dryRun {
            return .dryRun(try await call(args + ["--dry-run"], as: DependencyPlan.self))
        }
        struct Installation: Decodable {
            let installed: [String]
            let downloaded: [String]?
        }
        let result = try await call(args, as: Installation.self)
        var names = result.installed
        for component in result.downloaded ?? [] where !names.contains(component) {
            names.append(component)
        }
        return .installed(names)
    }

    private struct Status: Decodable {
        let ok: Bool
        let error: String?
        let missing: [String]?

        var message: String? {
            guard let error else { return nil }
            guard error == "missing_local_source", let missing else { return error }
            return (["Eksik veya geçersiz yerel dosyalar (\(error))"] + missing).joined(separator: "\n")
        }
    }

    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func call<T: Decodable & Sendable>(_ args: [String], as type: T.Type) async throws -> T {
        let executable = root.appending(path: "engine/runner")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw Failure(message: "Runner bulunamadı veya çalıştırılamıyor: \(executable.path)")
        }

        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = root
        process.arguments = args
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        // Drain both pipes concurrently. Register for exit before launching so
        // even a short-lived runner cannot finish before we start waiting.
        async let output = read(stdout)
        async let diagnostics = read(stderr)
        let exitCode: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { task in
                continuation.resume(returning: task.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                // No child will close the writers. Unblock both reads before unwinding.
                process.terminationHandler = nil
                try? stdout.fileHandleForWriting.close()
                try? stderr.fileHandleForWriting.close()
                continuation.resume(throwing: error)
            }
        }
        let (data, errors) = try await (output, diagnostics)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let status = try? decoder.decode(Status.self, from: data)
        guard status?.ok == true, exitCode == 0 else {
            let diagnostic = String(decoding: errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let stderrStatus = try? decoder.decode(Status.self, from: errors)
            throw Failure(message: status?.message ?? stderrStatus?.message ??
                (diagnostic.isEmpty ? "Runner geçersiz yanıt verdi." : diagnostic))
        }
        guard let value = try? decoder.decode(type, from: data) else {
            throw Failure(message: "Runner yanıtı beklenen biçimde değil.")
        }
        return value
    }

    private func read(_ pipe: Pipe) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try pipe.fileHandleForReading.readToEnd() ?? Data() })
            }
        }
    }
}
