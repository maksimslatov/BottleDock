import Foundation
import Observation

@MainActor
@Observable
final class Launcher {
    enum DependencyAction { case recommend, install }
    enum Activity: Equatable { case listing, creating, running, dependencies(DependencyAction) }

    private let runner: Runner
    private(set) var activity: Activity?
    private(set) var bottles: [Bottle] = []
    var name = ""
    var renderer = "d3dmetal"
    var selection: String? {
        didSet {
            guard oldValue != selection else { return }
            exe = nil
            errorMessage = nil
            logs = ""
            requestLogs()
        }
    }
    var exe: URL?
    var hud = false {
        didSet { preview = nil }
    }
    var dryRun = false {
        didSet {
            preview = nil
            if case .dryRun = dependencyResult { dependencyResult = nil }
        }
    }
    var errorMessage: String?
    private(set) var preview: Preview?
    private(set) var dependencyResult: DependencyResult?
    private(set) var logs = ""
    private(set) var logError: String?
    private(set) var logRequest = UUID()

    init(runner: Runner = .project) {
        self.runner = runner
    }

    var canCreate: Bool {
        activity == nil && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func reload() async {
        guard activity == nil else { return }
        activity = .listing
        defer { activity = nil }
        errorMessage = nil
        do {
            try await loadBottles(selecting: selection)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func create() async {
        guard canCreate else { return }
        activity = .creating
        defer { activity = nil }
        errorMessage = nil
        dependencyResult = nil
        do {
            let created = try await runner.create(name: name, renderer: renderer)
            name = ""
            try await loadBottles(selecting: created.name)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadBottles(selecting preferred: String?) async throws {
        bottles = try await runner.list()
        let next = bottles.first { $0.name == preferred }?.name ?? bottles.first?.name
        if selection == next {
            requestLogs()
        } else {
            selection = next
        }
    }

    func launch() async {
        guard activity == nil, let selection, let exe else { return }
        activity = .running
        defer { activity = nil }
        errorMessage = nil
        preview = nil
        dependencyResult = nil
        do {
            preview = try await runner.run(bottle: selection, exe: exe, hud: hud, dryRun: dryRun)
        } catch {
            errorMessage = error.localizedDescription
        }
        if !dryRun { requestLogs() }
    }

    func dependencies(_ action: DependencyAction) async {
        guard activity == nil, let selection else { return }
        activity = .dependencies(action)
        defer { activity = nil }
        errorMessage = nil
        preview = nil
        dependencyResult = nil
        let previewOnly = dryRun
        do {
            switch action {
            case .recommend:
                dependencyResult = try await runner.recommendDependencies(bottle: selection)
            case .install:
                dependencyResult = try await runner.installDependencies(bottle: selection, dryRun: previewOnly)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        // Refresh the log written by the installer without discarding the result.
        if action == .install && !previewOnly { logRequest = UUID() }
    }

    func requestLogs() {
        preview = nil
        dependencyResult = nil
        logError = nil
        logRequest = UUID()
    }

    func loadLogs() async {
        guard let selection else { return }
        let request = logRequest
        do {
            let text = try await runner.logs(bottle: selection)
            guard request == logRequest else { return }
            logs = text
            logError = nil
        } catch {
            guard request == logRequest else { return }
            logError = error.localizedDescription
        }
    }
}
