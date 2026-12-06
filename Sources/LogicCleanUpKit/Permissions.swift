import Foundation
import AppKit
import ApplicationServices

public struct PermissionStatus {
    public var accessibility: Bool = false
    public var automation: Bool = false
    public var automationError: String?
    public var message: String = ""

    public init() {}
}

public enum Permissions {

    /// Проверка «Универсального доступа» (Accessibility).
    /// Возвращает текущее состояние TCC без кеширования.
    public static func hasAccessibility() -> Bool {
        // Используем AXIsProcessTrustedWithOptions с prompt=false,
        // чтобы запросить актуальное состояние у TCC и не зависеть от кеша.
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: false] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Запрос разрешения Accessibility с показом системного диалога.
    public static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Проверка разрешения Automation для System Events.
    @MainActor
    public static func checkAutomation(prompt: Bool = false) -> (Bool, String?) {
        let runner = AppleScriptRunner()
        // Используем простой AppleScript, который требует доступ к System Events.
        let source: String
        if prompt {
            source = "tell application \"System Events\" to get name of first process"
        } else {
            source = "tell application \"System Events\" to get name of first process"
        }
        let result = runner.run(source)
        if let error = result.error {
            return (false, "\(result.errorNumber): \(error)")
        }
        return (true, nil)
    }

    @MainActor
    public static func check() -> PermissionStatus {
        var status = PermissionStatus()
        status.accessibility = hasAccessibility()
        let (automation, error) = checkAutomation()
        status.automation = automation
        status.automationError = error
        if !status.accessibility && !status.automation {
            status.message = "Нужны разрешения Accessibility и Automation (System Events)."
        } else if !status.accessibility {
            status.message = "Нужно разрешение Accessibility."
        } else if !status.automation {
            status.message = "Нужно разрешение Automation для System Events."
        }
        return status
    }

    public static func openAccessibilitySettings() {
        // Открываем System Settings > Privacy & Security > Accessibility
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    public static func openAutomationSettings() {
        // Открываем System Settings > Privacy & Security > Automation
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
        NSWorkspace.shared.open(url)
    }
}
