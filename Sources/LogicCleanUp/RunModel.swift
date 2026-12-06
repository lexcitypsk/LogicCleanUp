import Foundation
import SwiftUI
import AppKit
import LogicCleanUpKit

struct ProjectRow: Identifiable {
    enum State {
        case pending, running, cleaned, nothing, dryRun, skipped, failed
    }
    let id = UUID()
    let url: URL
    let name: String
    var bytes: Int64
    var files: Int
    var state: State = .pending
    var note: String = ""
    var freed: Int64 = 0
    var removed: Int = 0
}

@MainActor
final class RunModel: ObservableObject {

    @Published var folder: URL?
    @Published var rows: [ProjectRow] = []
    @Published var scanning = false
    @Published var running = false
    @Published var paused = false
    @Published var dryRun = true
    @Published var makeBackup = false
    @Published var quitLogicAfterRun = true

    @Published var stageText = "Выберите папку с проектами"
    @Published var currentName = ""
    @Published var logLines: [String] = []

    @Published var freedBytes: Int64 = 0
    @Published var removedFiles = 0
    @Published var doneCount = 0
    @Published var failedCount = 0
    @Published var skippedCount = 0
    @Published var elapsed: TimeInterval = 0
    @Published var reportURL: URL?
    @Published var permission = PermissionStatus()
    @Published var hasScanned = false

    var axTrusted: Bool { permission.accessibility && permission.automation }

    var config = Config.load()
    private var abortRequested = false

    init() {
        quitLogicAfterRun = config.quitLogicAfterRun
    }
    private var task: Task<Void, Never>?
    private var startedAt: Date?
    private var timer: Timer?
    private var logHandle: FileHandle?

    // MARK: - Производные значения

    var total: Int { rows.count }
    var cleanedCount: Int { rows.filter { $0.state == .cleaned }.count }
    var progress: Double {
        guard !rows.isEmpty else { return 0 }
        return Double(doneCount) / Double(rows.count)
    }
    var totalBytes: Int64 { rows.reduce(0) { $0 + $1.bytes } }
    var plannedBytes: Int64 { rows.reduce(0) { $0 + $1.freed } }

    func statusText(_ row: ProjectRow) -> String {
        switch row.state {
        case .pending: return "ожидает"
        case .running: return "в работе…"
        case .cleaned: return "очищен"
        case .nothing: return "нечего чистить"
        case .dryRun: return "проверен (пробный)"
        case .skipped: return row.note.isEmpty ? "пропущен" : "пропущен: \(row.note)"
        case .failed: return row.note.isEmpty ? "ошибка" : "ошибка: \(row.note)"
        }
    }

    // MARK: - Папка

    /// Папка, переданная аргументом командной строки:
    /// `open -a "Logic CleanUp" --args "/путь/к/проектам"`.
    private static var folderFromArguments: URL? {
        for argument in CommandLine.arguments.dropFirst() {
            if argument.hasPrefix("-") { continue }
            var isDirectory: ObjCBool = false
            let path = (argument as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    func loadFolderFromArgumentsIfNeeded() {
        guard folder == nil, !hasScanned, let url = Self.folderFromArguments else { return }
        load(folder: url)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        panel.message = "Выберите папку с проектами Logic Pro (.logicx)"
        if panel.runModal() == .OK, let url = panel.url {
            load(folder: url)
        }
    }

    func rescan() {
        guard let folder, !running else { return }
        load(folder: folder)
    }

    func load(folder url: URL) {
        folder = url
        hasScanned = true
        scanning = true
        rows = []
        doneCount = 0
        freedBytes = 0
        removedFiles = 0
        failedCount = 0
        skippedCount = 0
        reportURL = nil
        logLines = []
        log("Папка: \(url.path)")
        Task {
            let scanned = await Task.detached { () -> [(URL, DiskStats)] in
                ProjectScanner.projects(in: url).map { ($0, Disk.stats($0)) }
            }.value
            let newRows = scanned.map { entry in
                ProjectRow(url: entry.0,
                           name: entry.0.deletingPathExtension().lastPathComponent,
                           bytes: entry.1.bytes,
                           files: entry.1.files)
            }
            rows = newRows
            scanning = false
            stageText = newRows.isEmpty ? "В папке нет проектов .logicx" : "Готов к запуску"
            let totalSize = newRows.reduce(Int64(0)) { $0 + $1.bytes }
            log("Найдено проектов: \(newRows.count), суммарный размер: \(Fmt.bytes(totalSize))")
        }
    }

    // MARK: - Запуск

    func start() {
        guard !running, !rows.isEmpty else { return }
        // Пробный автоматический старт: проверяем разрешения, но НЕ блокируем выполнение.
        // Автоматически НЕ открываем настройки разрешений; проверка в Settings.
        permission = Permissions.check()
        log("[permissions] accessibility=\(permission.accessibility) automation=\(permission.automation) automationError=\(permission.automationError ?? "")")
        // Не блокируем запуск и не показываем окно ошибки, если разрешения не распознаны:
        // пробуем выполнить пробный проход и перепроверяем. Лог остаётся только диагностическим.

        if Screen.isLocked {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Mac заблокирован"
            alert.informativeText = "Разблокируйте экран: пока показ экрана заблокирован, Logic Pro не реагирует на нажатия меню и кнопок."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            stageText = "Экран заблокирован"
            return
        }

        if !dryRun {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Очистить \(rows.count) проект(ов)?"
            alert.informativeText = """
            Logic Pro удалит неиспользуемые файлы из проектов. Отменить это будет нельзя.

            Пробный прогон только открывает окно Clean Up и показывает объём, ничего не удаляя.
            """
            alert.addButton(withTitle: "Начать очистку")
            alert.addButton(withTitle: "Отмена")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        abortRequested = false
        paused = false
        running = true
        startedAt = Date()
        elapsed = 0
        freedBytes = 0
        removedFiles = 0
        doneCount = 0
        failedCount = 0
        skippedCount = 0
        reportURL = nil
        for i in rows.indices {
            rows[i].state = .pending
            rows[i].note = ""
            rows[i].freed = 0
            rows[i].removed = 0
        }
        openLogFile()

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let started = self.startedAt else { return }
                self.elapsed = Date().timeIntervalSince(started)
            }
        }

        task = Task { await self.runAll() }
    }

    func togglePause() {
        guard running else { return }
        paused.toggle()
        stageText = paused ? "Пауза" : "Продолжаю"
        log(paused ? "Пауза" : "Продолжение")
    }

    func stop() {
        guard running else { return }
        abortRequested = true
        stageText = "Останавливаюсь после текущего шага…"
        log("Запрошена остановка")
    }

    private func runAll() async {
        guard let folder else { return }
        log("=== Старт · режим: \(dryRun ? "пробный прогон" : "очистка") · резервные копии: \(makeBackup ? "да" : "нет") ===")

        if !LogicApp.isRunning {
            log("Logic Pro не запущен — запускаю")
            _ = LogicApp.launch()
        }
        guard await LogicApp.ensureRunning(timeout: 120) else {
            log("Logic Pro не запустился")
            finish(reason: "Logic Pro не запустился")
            return
        }
        log("Logic Pro запущен (pid \(LogicApp.pid ?? 0))")

        var cfg = config
        cfg.makeBackup = makeBackup
        cfg.dryRun = dryRun
        let bridge = UIBridge(processName: "Logic Pro", log: { [weak self] text in self?.log(text) })
        let cleaner = ProjectCleaner(
            bridge: bridge,
            config: cfg,
            dryRun: dryRun,
            log: { [weak self] text in self?.log(text) },
            stage: { [weak self] text in self?.stageText = text },
            shouldAbort: { [weak self] in self?.abortRequested ?? true }
        )

        let urls = rows.map(\.url)
        for (index, url) in urls.enumerated() {
            if abortRequested { break }
            while paused && !abortRequested {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            if abortRequested { break }
            guard index < rows.count else { break }
            currentName = rows[index].name
            rows[index].state = .running
            stageText = "Проект \(index + 1) из \(urls.count): \(rows[index].name)"
            log("— Проект \(index + 1)/\(urls.count): \(rows[index].name)")

            let result = await cleaner.run(projectURL: url)
            apply(result, at: index)

            if index < urls.count - 1 {
                try? await Task.sleep(nanoseconds: UInt64(max(0, config.pauseBetweenProjects) * 1_000_000_000))
            }
        }

        if abortRequested {
            for i in rows.indices where rows[i].state == .pending {
                rows[i].state = .skipped
                rows[i].note = "остановлено пользователем"
            }
            skippedCount = rows.filter { $0.state == .skipped }.count
        }
        finish(reason: abortRequested ? "Остановлено" : nil)
    }

    private func apply(_ result: ProjectResult, at index: Int) {
        guard index < rows.count else { return }
        doneCount += 1
        switch result.outcome {
        case .cleaned(let freed, let files):
            rows[index].state = .cleaned
            rows[index].freed = freed
            rows[index].removed = files
            freedBytes += freed
            removedFiles += files
        case .nothingToClean:
            rows[index].state = .nothing
        case .dryRun(let planned):
            rows[index].state = .dryRun
            rows[index].note = "в диалоге \(Fmt.bytes(planned))"
        case .skipped(let why):
            rows[index].state = .skipped
            rows[index].note = why
            skippedCount += 1
        case .failed(let why):
            rows[index].state = .failed
            rows[index].note = why
            failedCount += 1
        }
    }

    private func finish(reason: String?) {
        running = false
        paused = false
        currentName = ""
        timer?.invalidate()
        timer = nil
        if let started = startedAt {
            elapsed = Date().timeIntervalSince(started)
        }
        stageText = reason ?? "Готово"

        let reportRows = rows.map { row -> ReportRow in
            ReportRow(name: row.name,
                      path: row.url.path,
                      beforeBytes: row.bytes,
                      afterBytes: max(0, row.bytes - row.freed),
                      freedBytes: row.freed,
                      filesBefore: row.files,
                      filesAfter: max(0, row.files - row.removed),
                      status: statusText(row))
        }
        if !reportRows.isEmpty {
            reportURL = Report.write(rows: reportRows,
                                     folder: folder?.path ?? "",
                                     dryRun: dryRun,
                                     startedAt: startedAt ?? Date(),
                                     finishedAt: Date())
        }

        log("=== Итог: очищено \(cleanedCount) из \(rows.count), освобождено \(Fmt.bytes(freedBytes)), файлов \(Fmt.files(removedFiles)) ===")
        if let reportURL {
            log("Отчёт: \(reportURL.path)")
        }
        if quitLogicAfterRun && reason == nil {
            if LogicApp.requestQuit() {
                log("Logic Pro: отправлена команда завершения")
            }
        }
        logHandle?.closeFile()
        logHandle = nil
    }

    // MARK: - Прочее

    func openAccessibilitySettings() {
        Permissions.openAccessibilitySettings()
    }

    func openAutomationSettings() {
        Permissions.openAutomationSettings()
    }

    func refreshTrust() {
        let s = Permissions.check()
        permission = s
        log("[check] accessibility=\(s.accessibility) automation=\(s.automation) automationError=\(s.automationError ?? "") trusted=\(Permissions.hasAccessibility())")
        // Перепроверка через системный API напрямую, без кеша.
        permission.accessibility = Permissions.hasAccessibility()
    }

    func requestPermissions() {
        if !Permissions.hasAccessibility() { Permissions.requestAccessibility() }
        permission = Permissions.check()
    }

    func openReport() {
        if let reportURL {
            NSWorkspace.shared.activateFileViewerSelecting([reportURL])
        }
    }

    private func log(_ text: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let line = "[\(formatter.string(from: Date()))] \(text)"
        logLines.append(line)
        if logLines.count > 5000 {
            logLines.removeFirst(logLines.count - 5000)
        }
        if let handle = logHandle, let data = (line + "\n").data(using: .utf8) {
            try? handle.write(contentsOf: data)
        }
    }

    private func openLogFile() {
        let dir = Config.supportDir.appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let url = dir.appendingPathComponent("run \(formatter.string(from: Date())).log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        logHandle = try? FileHandle(forWritingTo: url)
    }
}
