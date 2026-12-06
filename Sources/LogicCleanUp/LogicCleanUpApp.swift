import SwiftUI
import AppKit
import LogicCleanUpKit

@main
struct LogicCleanUpApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("Logic CleanUp by CDXXXVI") {
            ContentView()
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentMinSize)
        .windowStyle(.titleBar)
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        // Механизм проверки разрешения доступа в настройках (вместо автоматического открытия при запуске).
        Settings {
            PermissionSettingsView()
                .preferredColorScheme(.dark)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        // Не открываем автоматически настройки разрешений при запуске.
        // Проверка разрешения доступа реализована в Settings (PermissionSettingsView) и в permission-status.json.
        writePermissionStatus()
    }

    @MainActor
    func writePermissionStatus() {
        let status = Permissions.check()
        let payload: [String: Any] = [
            "accessibility": status.accessibility,
            "automation": status.automation,
            "automationError": status.automationError ?? "",
            "message": status.message,
            "trusted": Permissions.hasAccessibility(),
        ]
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("LogicCleanUp").appendingPathComponent("permission-status.json")
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])) ?? Data()
        try? data.write(to: url)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in
            writePermissionStatus()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
