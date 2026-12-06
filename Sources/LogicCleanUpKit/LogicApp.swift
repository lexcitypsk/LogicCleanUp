import Foundation
import AppKit

public enum LogicApp {

    public static let bundleID = "com.apple.logic10"
    public static let appURL = URL(fileURLWithPath: "/Applications/Logic Pro.app")

    public static var runningApplication: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })
    }

    public static var isRunning: Bool { runningApplication != nil }

    public static var pid: pid_t? { runningApplication?.processIdentifier }

    public static func activate() {
        runningApplication?.activate(options: [.activateAllWindows])
    }

    /// Корректно завершает Logic Pro (если запущен).
    @discardableResult
    public static func requestQuit() -> Bool {
        guard let app = runningApplication else { return true }
        return app.terminate()
    }

    public static func launch() -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        var ok = false
        let semaphore = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            ok = (error == nil)
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 30)
        return ok
    }

    /// Гарантирует, что Logic Pro запущен.
    @MainActor
    public static func ensureRunning(timeout: Double = 90) async -> Bool {
        if isRunning { return true }
        _ = launch()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if isRunning { return true }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        return isRunning
    }
}

public enum ProjectScanner {
    public static func projects(in folder: URL) -> [URL] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: folder,
                                                 includingPropertiesForKeys: [.isDirectoryKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        return items
            .filter { $0.pathExtension.lowercased() == "logicx" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}
