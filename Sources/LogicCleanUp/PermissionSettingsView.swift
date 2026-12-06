import SwiftUI
import AppKit
import LogicCleanUpKit

/// Механизм проверки разрешения доступа в настройках приложения.
/// Вместо автоматического открытия системных настроек при запуске,
/// пользователь проверяет Accessibility / Automation здесь и нажимает «Проверить».
struct PermissionSettingsView: View {

    @State private var status = PermissionStatus()

    var body: some View {
        Form {
            Section {
                permissionRow(title: "Accessibility (Универсальный доступ)",
                              granted: status.accessibility,
                              subtitle: status.accessibility
                                ? "Разрешено"
                                : "Не разрешено")
                permissionRow(title: "Automation (System Events)",
                              granted: status.automation,
                              subtitle: status.automation
                                ? "Разрешено"
                                : (status.automationError ?? "Не разрешено"))
                if !status.message.isEmpty {
                    Text(status.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Разрешения")
            }

            Section {
                Button("Открыть Accessibility в настройках") {
                    Permissions.openAccessibilitySettings()
                }
                Button("Открыть Automation в настройках") {
                    Permissions.openAutomationSettings()
                }
            } header: {
                Text("Настройки конфиденциальности macOS")
            }

            Section {
                Button("Проверить") { refresh() }
            }
        }
        .formStyle(.grouped)
        .padding()
        .frame(width: 460)
        .onAppear { refresh() }
    }

    private func permissionRow(title: String, granted: Bool, subtitle: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @MainActor
    private func refresh() {
        // Проверка разрешения доступа через системный TCC API без кеша.
        var s = Permissions.check()
        s.accessibility = Permissions.hasAccessibility()
        status = s
    }
}
