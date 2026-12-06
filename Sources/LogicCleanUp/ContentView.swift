import SwiftUI
import AppKit
import LogicCleanUpKit

/// Палитра в духе Logic Pro: тёмный интерфейс, сдержанные панели, холодный акцент.
private enum LPTheme {
    static let window = Color(red: 0.125, green: 0.125, blue: 0.135)
    static let panel = Color(red: 0.165, green: 0.165, blue: 0.175)
    static let panelAlt = Color(red: 0.145, green: 0.145, blue: 0.155)
    static let inset = Color(red: 0.105, green: 0.105, blue: 0.115)
    static let elevated = Color(red: 0.195, green: 0.195, blue: 0.205)
    static let border = Color.white.opacity(0.10)
    static let borderSoft = Color.white.opacity(0.06)
    static let text = Color(red: 0.92, green: 0.92, blue: 0.93)
    static let textSub = Color(red: 0.62, green: 0.63, blue: 0.66)
    static let textDim = Color(red: 0.42, green: 0.43, blue: 0.46)
    static let accent = Color(red: 0.24, green: 0.55, blue: 0.98)
    static let accent2 = Color(red: 0.42, green: 0.72, blue: 1.0)
    static let meter = Color(red: 0.34, green: 0.82, blue: 0.50)
    static let warn = Color(red: 0.98, green: 0.72, blue: 0.28)
    static let danger = Color(red: 0.95, green: 0.38, blue: 0.36)
}

struct ContentView: View {

    @StateObject private var model = RunModel()

    var body: some View {
        VStack(spacing: 0) {
            controlStrip
            // Окно ошибки/предупреждения о разрешениях скрываем при начале процесса,
            // чтобы оно пропадало и не блокировало выполнение.
            if !model.axTrusted && !model.running {
                permissionBanner
            }
            LPDivider()
            statsRow
            LPDivider()
            HSplitView {
                projectList
                    .frame(minWidth: 560, idealWidth: 680)
                    .background(LPTheme.panelAlt)
                logPane
                    .frame(minWidth: 360, idealWidth: 440)
                    .background(LPTheme.inset)
            }
            LPDivider()
            footer
        }
        .frame(minWidth: 1060, minHeight: 700)
        .background(LPTheme.window)
        .foregroundStyle(LPTheme.text)
        .tint(LPTheme.accent)
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .toolbarBackground(LPTheme.panel, for: .windowToolbar)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { model.chooseFolder() } label: {
                    Label("Папка…", systemImage: "folder")
                }
                .disabled(model.running)
                .help(model.folder?.path ?? "Выбрать папку с проектами .logicx")

                Button { model.rescan() } label: {
                    Label("Обновить", systemImage: "arrow.clockwise")
                }
                .disabled(model.folder == nil || model.running)
                .help("Пересканировать папку")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if model.running {
                    Button { model.togglePause() } label: {
                        Label(model.paused ? "Продолжить" : "Пауза",
                              systemImage: model.paused ? "play.fill" : "pause.fill")
                    }
                    Button(role: .destructive) { model.stop() } label: {
                        Label("Стоп", systemImage: "stop.fill")
                    }
                }
                Button { model.start() } label: {
                    Label("Старт", systemImage: "play.fill")
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.running || model.rows.isEmpty)
                .help("Запустить обработку (⌘⏎)")
            }
            ToolbarItem(placement: .automatic) {
                Button { model.openReport() } label: {
                    Label("Отчёт", systemImage: "doc.text")
                }
                .disabled(model.reportURL == nil)
            }
        }
        .navigationTitle("")
        .onAppear {
            model.refreshTrust()
            model.loadFolderFromArgumentsIfNeeded()
        }
    }

    // MARK: - Панель управления (контекст текущего экрана)

    private var controlStrip: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Logic CleanUp by CDXXXVI")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LPTheme.text)
                HStack(spacing: 6) {
                    Image(systemName: model.folder == nil ? "folder.badge.questionmark" : "folder.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(model.folder == nil ? LPTheme.textDim : LPTheme.accent2)
                    Text(model.folder?.path ?? "Папка с проектами .logicx не выбрана")
                        .font(.system(size: 11))
                        .foregroundStyle(model.folder == nil ? LPTheme.textDim : LPTheme.textSub)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(model.folder?.path ?? "")
                }
            }

            Spacer(minLength: 12)

            HStack(spacing: 16) {
                modeToggle("Пробный прогон", isOn: $model.dryRun,
                           help: "Открыть Clean Up и показать объём, но не удалять файлы")
                modeToggle("Резервные копии", isOn: $model.makeBackup,
                           help: "Копировать проект в _LogicCleanUpBackup перед очисткой")
                modeToggle("Закрыть Logic", isOn: $model.quitLogicAfterRun,
                           help: "Автоматически завершить Logic Pro после окончания обработки")
            }

            if model.running {
                statusPill
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            LinearGradient(colors: [LPTheme.panel, LPTheme.panelAlt.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func modeToggle(_ title: String, isOn: Binding<Bool>, help: String) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.system(size: 11))
            .foregroundStyle(LPTheme.textSub)
            .disabled(model.running)
            .help(help)
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.paused ? LPTheme.warn : LPTheme.meter)
                .frame(width: 6, height: 6)
                .shadow(color: (model.paused ? LPTheme.warn : LPTheme.meter).opacity(0.6), radius: 3)
            Text(model.paused ? "Пауза" : "Выполняется")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(LPTheme.textSub)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(LPTheme.elevated))
        .overlay(Capsule().strokeBorder(LPTheme.border, lineWidth: 1))
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(LPTheme.warn)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.permission.message.isEmpty ? "Нужны разрешения" : model.permission.message)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LPTheme.text)
                Text("Универсальный доступ: LogicCleanUp. Automation: LogicCleanUp → System Events.")
                    .font(.system(size: 11))
                    .foregroundStyle(LPTheme.textSub)
            }
            Spacer()
            Button("Accessibility") { model.openAccessibilitySettings() }.buttonStyle(.bordered).controlSize(.small)
            Button("Automation") { model.openAutomationSettings() }.buttonStyle(.bordered).controlSize(.small)
            Button("Проверить") { model.refreshTrust() }.buttonStyle(.bordered).controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(LPTheme.warn.opacity(0.14))
        .overlay(alignment: .bottom) { Rectangle().fill(LPTheme.borderSoft).frame(height: 1) }
    }

    // MARK: - Статистика

    private var statsRow: some View {
        HStack(spacing: 8) {
            statCard(title: "Проекты",
                     value: "\(model.doneCount) / \(model.total)",
                     subtitle: model.total > 0 ? "в очереди \(Fmt.files(model.total))" : "нет проектов",
                     tint: LPTheme.text)
            statCard(title: "Освобождено",
                     value: Fmt.bytes(model.freedBytes),
                     subtitle: "на диске",
                     tint: LPTheme.meter)
            statCard(title: "Файлов удалено",
                     value: Fmt.files(model.removedFiles),
                     subtitle: "кэш, дубли, undo",
                     tint: LPTheme.text)
            statCard(title: "Нечего чистить",
                     value: "\(model.rows.filter { $0.state == .nothing }.count)",
                     subtitle: "проектов",
                     tint: LPTheme.textSub)
            statCard(title: "Ошибки",
                     value: "\(model.failedCount)",
                     subtitle: model.skippedCount > 0 ? "пропущено \(model.skippedCount)" : "—",
                     tint: model.failedCount > 0 ? LPTheme.danger : LPTheme.textSub)
            statCard(title: "Прошло",
                     value: Fmt.duration(model.elapsed),
                     subtitle: model.dryRun ? "пробный режим" : "боевой режим",
                     tint: LPTheme.accent2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(LPTheme.panelAlt)
    }

    private func statCard(title: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(LPTheme.textDim)
                .tracking(0.4)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(LPTheme.textSub)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LPTheme.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(LPTheme.border, lineWidth: 1)
        )
    }

    // MARK: - Список проектов

    private var projectList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Проекты")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LPTheme.text)
                if model.scanning {
                    ProgressView().controlSize(.small).tint(LPTheme.accent)
                }
                Spacer()
                if !model.rows.isEmpty {
                    Text("\(model.rows.count)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(LPTheme.textSub)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(LPTheme.borderSoft))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(LPTheme.panel)
            LPDivider()

            if model.rows.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg.rectangle")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(LPTheme.textDim)
                    Text(model.scanning ? "Сканирую папку…" : "Выберите папку с проектами .logicx")
                        .font(.system(size: 12))
                        .foregroundStyle(LPTheme.textSub)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LPTheme.panelAlt)
            } else {
                Table(model.rows) {
                    TableColumn("Проект") { row in
                        Text(row.name)
                            .font(.system(size: 12))
                            .foregroundStyle(LPTheme.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(row.url.path)
                    }
                    .width(min: 220, ideal: 300)

                    TableColumn("Размер") { row in
                        Text(Fmt.bytes(row.bytes))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(LPTheme.textSub)
                    }
                    .width(min: 78, ideal: 96)

                    TableColumn("Статус") { row in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(color(for: row.state))
                                .frame(width: 7, height: 7)
                            Text(model.statusText(row))
                                .font(.system(size: 11))
                                .foregroundStyle(LPTheme.text)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .help(model.statusText(row))
                    }
                    .width(min: 150, ideal: 230)

                    TableColumn("Освобождено") { row in
                        Text(row.freed > 0 ? Fmt.bytes(row.freed) : "—")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(row.freed > 0 ? LPTheme.meter : LPTheme.textDim)
                    }
                    .width(min: 90, ideal: 110)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: true))
                .scrollContentBackground(.hidden)
                .background(LPTheme.panelAlt)
            }
        }
    }

    private func color(for state: ProjectRow.State) -> Color {
        switch state {
        case .pending: return LPTheme.textDim
        case .running: return LPTheme.warn
        case .cleaned: return LPTheme.meter
        case .nothing: return LPTheme.textSub
        case .dryRun: return LPTheme.accent2
        case .skipped: return LPTheme.warn
        case .failed: return LPTheme.danger
        }
    }

    // MARK: - Журнал

    private var logPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Журнал")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LPTheme.text)
                Spacer()
                Button { model.openReport() } label: {
                    Label("Отчёт", systemImage: "doc.text")
                        .font(.system(size: 11))
                }
                .buttonStyle(.link)
                .disabled(model.reportURL == nil)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(LPTheme.panel)
            LPDivider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.logLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(LPTheme.textSub)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(10)
                }
                .background(LPTheme.inset)
                .onChange(of: model.logLines.count) { _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
    }

    // MARK: - Подвал

    private var footer: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Text(model.stageText)
                    .font(.system(size: 11))
                    .foregroundStyle(LPTheme.textSub)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if model.total > 0 {
                    Text("\(Int(model.progress * 100)) %")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(LPTheme.accent2)
                }
            }
            ProgressView(value: model.progress)
                .progressViewStyle(.linear)
                .tint(LPTheme.accent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(LPTheme.panel)
    }

    // MARK: - Компоненты темы

    private func lpButton(_ title: String, systemImage: String,
                          role: ButtonRole? = nil, disabled: Bool,
                          action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(disabled)
    }

    private func lpIconButton(systemImage: String, disabled: Bool, help: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 11))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(disabled)
        .help(help)
    }
}

private struct LPDivider: View {
    var body: some View { Rectangle().fill(LPTheme.border).frame(height: 1) }
}

private struct LPVDivider: View {
    var body: some View { Rectangle().fill(LPTheme.border).frame(width: 1, height: 22) }
}
