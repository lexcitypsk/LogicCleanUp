import Foundation
import AppKit

/// Последовательный прогон списка проектов — используется CLI.
@MainActor
public final class Runner {

    public let config: Config
    public var dryRun: Bool
    public var log: (String) -> Void
    public var onResult: ((URL, ProjectResult) -> Void)?
    public var shouldAbort: () -> Bool

    public init(config: Config,
                dryRun: Bool,
                log: @escaping (String) -> Void,
                shouldAbort: @escaping () -> Bool = { false }) {
        self.config = config
        self.dryRun = dryRun
        self.log = log
        self.shouldAbort = shouldAbort
    }

    public func run(projects: [URL]) async -> [(URL, ProjectResult)] {
        var results: [(URL, ProjectResult)] = []
        if Screen.isLocked {
            log("Экран Mac заблокирован — разблокируйте его и запустите снова")
            return results
        }
        guard Permissions.hasAccessibility() else {
            log("Нет разрешения Accessibility: System Settings → Privacy & Security → Accessibility.")
            return results
        }
        if !LogicApp.isRunning {
            log("Запускаю Logic Pro…")
            _ = LogicApp.launch()
        }
        guard await LogicApp.ensureRunning() else {
            log("Logic Pro не запустился")
            return results
        }

        let bridge = UIBridge(processName: "Logic Pro", log: log)
        let cleaner = ProjectCleaner(bridge: bridge,
                                     config: config,
                                     dryRun: dryRun,
                                     log: log,
                                     stage: { _ in },
                                     shouldAbort: shouldAbort)
        for (index, url) in projects.enumerated() {
            if shouldAbort() { break }
            log("[\(index + 1)/\(projects.count)] \(url.deletingPathExtension().lastPathComponent)")
            let result = await cleaner.run(projectURL: url)
            results.append((url, result))
            onResult?(url, result)
            if index < projects.count - 1 {
                try? await Task.sleep(nanoseconds: UInt64(max(0, config.pauseBetweenProjects) * 1_000_000_000))
            }
        }
        if config.quitLogicAfterRun && !shouldAbort() {
            if LogicApp.requestQuit() {
                log("Logic Pro: отправлена команда завершения")
            }
        }
        return results
    }
}
