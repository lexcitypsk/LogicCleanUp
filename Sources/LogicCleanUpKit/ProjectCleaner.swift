import Foundation
import AppKit

public enum Outcome: Equatable {
    case cleaned(freed: Int64, files: Int)
    case nothingToClean
    case dryRun(planned: Int64)
    case skipped(String)
    case failed(String)

    public var isFailure: Bool { if case .failed = self { return true }; return false }
}

public struct ProjectResult {
    public let outcome: Outcome
    public let before: DiskStats
    public let after: DiskStats
}

/// Полный цикл для одного проекта:
/// открыть → закрыть всплывающие окна → File ▸ Project Management ▸ Clean Up…
/// → отметить все виды файлов → OK → закрыть проект без сохранения.
@MainActor
public final class ProjectCleaner {

    public let bridge: UIBridge
    public var config: Config
    public var log: (String) -> Void
    public var stage: (String) -> Void
    public var shouldAbort: () -> Bool
    public var dryRun: Bool

    private var presses = 0
    private let maxPresses = 80
    private var unknownDialogLogged: Set<String> = []

    public init(bridge: UIBridge,
                config: Config,
                dryRun: Bool,
                log: @escaping (String) -> Void,
                stage: @escaping (String) -> Void,
                shouldAbort: @escaping () -> Bool) {
        self.bridge = bridge
        self.config = config
        self.dryRun = dryRun
        self.log = log
        self.stage = stage
        self.shouldAbort = shouldAbort
        bridge.log = log
    }

    // MARK: - Публичный вход

    public func run(projectURL: URL) async -> ProjectResult {
        let name = projectURL.deletingPathExtension().lastPathComponent
        let before = Disk.stats(projectURL)

        if Screen.isLocked {
            log("Экран Mac заблокирован — автоматизация интерфейса невозможна")
            return ProjectResult(outcome: .skipped("экран заблокирован"),
                                 before: before, after: before)
        }

        if config.makeBackup {
            stage("Резервная копия")
            log("Делаю резервную копию «\(name)»…")
            if !backup(projectURL: projectURL) {
                log("Резервная копия не удалась — проект пропущен")
                return ProjectResult(outcome: .failed("резервная копия не удалась"),
                                     before: before, after: before)
            }
        }

        stage("Открытие проекта")
        log("Открываю «\(name)» (\(Fmt.bytes(before.bytes)), файлов: \(before.files))")
        let titlesBefore = Set(bridge.snapshot().windows.map(\.title))
        guard openProject(projectURL) else {
            return ProjectResult(outcome: .failed("не удалось передать файл в Logic"),
                                 before: before, after: Disk.stats(projectURL))
        }
        guard await waitForOpen(name: name, titlesBefore: titlesBefore) else {
            log("Проект не открылся за \(Int(config.openTimeout)) с")
            _ = await closeProject(name: name)
            return ProjectResult(outcome: .failed("проект не открылся"),
                                 before: before, after: Disk.stats(projectURL))
        }
        stage("Загрузка проекта")
        await dismissDialogs(seconds: 3, context: .opening)
        if shouldAbort() {
            _ = await closeProject(name: name)
            return ProjectResult(outcome: .skipped("остановлено пользователем"),
                                 before: before, after: Disk.stats(projectURL))
        }

        stage("File ▸ Project Management ▸ Clean Up…")
        guard await triggerCleanUp(name: name) else {
            log("Не удалось открыть меню Clean Up")
            _ = await closeProject(name: name)
            return ProjectResult(outcome: .failed("меню Clean Up недоступно"),
                                 before: before, after: Disk.stats(projectURL))
        }

        stage("Диалог очистки")
        guard let dialog = await waitForCleanUpDialog() else {
            let nothing = modalSurfaces(bridge.snapshot()).contains { sheet in
                sheet.texts.contains { Matcher.matches($0, patterns: config.nothingPatterns) }
            }
            _ = await closeProject(name: name)
            if nothing {
                log("Очищать нечего")
                return ProjectResult(outcome: .nothingToClean, before: before, after: Disk.stats(projectURL))
            }
            log("Диалог очистки не появился")
            return ProjectResult(outcome: .failed("диалог очистки не появился"),
                                 before: before, after: Disk.stats(projectURL))
        }

        let plan = inspect(dialog)
        log("Диалог: категорий \(plan.checkboxes.count), сумма в диалоге \(Fmt.bytes(plan.bytes))")
        if !plan.labels.isEmpty {
            log("Категории: " + plan.labels.joined(separator: "; "))
        }

        if dryRun {
            log("Пробный прогон: нажимаю Cancel, ничего не удаляю")
            pressCancel(in: dialog)
            _ = await closeProject(name: name)
            return ProjectResult(outcome: .dryRun(planned: plan.bytes), before: before, after: Disk.stats(projectURL))
        }

        // Logic не показывает размеры в этом диалоге. Если размеры неизвестны,
        // единственный способ понять «есть ли что чистить» — выполнить очистку
        // и сравнить размер пакета до и после: Clean Up не трогает используемые файлы.
        if plan.hasKnownSizes && plan.bytes == 0 && !config.forceCleanWhenSizeUnknown {
            log("В диалоге нулевые размеры — чистить нечего, закрываю без сохранения")
            pressCancel(in: dialog)
            _ = await closeProject(name: name)
            return ProjectResult(outcome: .nothingToClean, before: before, after: Disk.stats(projectURL))
        }

        var checked = 0, failedToCheck = 0
        for box in plan.checkboxes where box.enabled {
            if bridge.setCheckbox(box, in: dialog, on: true) { checked += 1 } else { failedToCheck += 1 }
        }
        log("Отмечено категорий: \(checked)" + (failedToCheck > 0 ? ", не удалось: \(failedToCheck)" : ""))

        stage("Очистка")
        guard pressOK(in: dialog) else {
            log("Не удалось нажать OK в диалоге очистки")
            _ = await closeProject(name: name)
            return ProjectResult(outcome: .failed("нет кнопки OK"),
                                 before: before, after: Disk.stats(projectURL))
        }
        await dismissDialogs(seconds: 3, context: .confirming)
        await waitForCleaningDone(projectURL: projectURL, dialog: dialog)

        stage("Закрытие проекта")
        let statsNow = Disk.stats(projectURL)
        let freedNow = max(0, before.bytes - statsNow.bytes)
        let filesNow = max(0, before.files - statsNow.files)
        let closed = await closeProject(name: name, shouldSave: freedNow > 0 || filesNow > 0)
        if !closed {
            log("Не удалось закрыть проект без сохранения — оставляю открытым")
        }
        await pause(0.6)

        let after = Disk.stats(projectURL)
        let freed = max(0, before.bytes - after.bytes)
        let files = max(0, before.files - after.files)
        if freed == 0 && files == 0 {
            log("Очистка выполнена, но удалять было нечего")
            return ProjectResult(outcome: .nothingToClean, before: before, after: after)
        }
        log("Готово: освобождено \(Fmt.bytes(freed)), файлов удалено \(files)")
        return ProjectResult(outcome: .cleaned(freed: freed, files: files),
                             before: before, after: after)
    }

    // MARK: - Открытие

    private func openProject(_ url: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "Logic Pro", url.path]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            log("open: \(error.localizedDescription)")
            return false
        }
    }

    private func waitForOpen(name: String, titlesBefore: Set<String>) async -> Bool {
        // Если нет доступа к Accessibility, System Events не отдаёт дерево окон.
        // Не зависаем на openTimeout: возвращаем результат быстро.
        if !Permissions.hasAccessibility() {
            // `open -a` уже вызван; пробуем не ждать 300 секунд.
            // Логируем диагностику, чтобы пользователь знал, в чем причина.
            log("waitForOpen: Accessibility не довериана — пропускаем ожидание открытия проекта")
            await pause(max(0.2, config.settle))
            return true
        }
        let deadline = Date().addingTimeInterval(config.openTimeout)
        var appearedAt: Date?
        while Date() < deadline {
            if shouldAbort() { return false }
            let snap = bridge.snapshot()
            if projectWindow(in: snap, name: name) != nil || hasNewWindow(snap, titlesBefore: titlesBefore) {
                if appearedAt == nil { appearedAt = Date() }
            }
            if let appearedAt,
               Date().timeIntervalSince(appearedAt) > config.settle,
               modalSurfaces(snap).isEmpty {
                return true
            }
            if dismissDialogsOnce(snap, context: .opening) { continue }
            await pause(0.4)
        }
        return projectWindow(in: bridge.snapshot(), name: name) != nil
    }

    private func hasNewWindow(_ snap: UISnapshot, titlesBefore: Set<String>) -> Bool {
        snap.windows.contains { !titlesBefore.contains($0.title) && !$0.title.isEmpty }
    }

    /// Окно Logic Pro о недоступных плагинах (например, «The plug-in named "X" isn't available on your system…»).
    /// Единственная кнопка обычно «Continue» — безопасно продолжить, не устанавливать и не открывать поиск.
    private func isMissingPluginsDialog(_ surface: UISurface) -> Bool {
        let text = ([surface.title] + surface.texts + surface.buttons.map(\.label)).joined(separator: " ")
        let n = Matcher.norm(text)
        let patterns = [
            "isn't available on your system",
            "is not available on your system",
            "isn't available on this system",
            "plug-in named",
            "plugin named",
            "plug-in named",
            "плагин недоступ",
            "плагин не найден",
            "плагин не установлен",
            "недоступный плагин",
            "missing plug-in",
            "missing plugin",
        ]
        return patterns.contains { n.contains(Matcher.norm($0)) }
    }

    // MARK: - Меню Clean Up

    private func triggerCleanUp(name: String) async -> Bool {
        // Проверяем Accessibility прямо перед операцией — состояние TCC может измениться.
        let axTrusted = Permissions.hasAccessibility()
        if !axTrusted {
            log("Clean Up: Accessibility не довериана, меню не нажимаю (см. Настройки → Проверить)")
            // Не блокируем выполнение, но информируем пользователя.
            // Можно открыть Settings через PermissionSettingsView для проверки.
            return false
        }
        let deadline = Date().addingTimeInterval(config.menuTimeout)
        var attempt = 0
        while Date() < deadline {
            if shouldAbort() { return false }
            bridge.activate()
            let snap = bridge.snapshot()
            if dismissDialogsOnce(snap, context: .opening) { continue }
            attempt += 1
            let result = bridge.clickMenu([config.fileMenu, config.projectManagement, config.cleanUp])
            if result == .clicked {
                log("Меню Clean Up нажато")
                return true
            }
            if attempt == 1 || attempt % 5 == 0 {
                log("Clean Up пока недоступен (\(describe(result))), попытка \(attempt)")
            }
            await pause(1.0)
        }
        log("Меню верхнего уровня: " + bridge.menuBarItemNames().joined(separator: ", "))
        log("File: " + bridge.menuItemNames(top: config.fileMenu).joined(separator: ", "))
        log("Project Management: " + bridge.menuItemNames(top: config.fileMenu,
                                                          parent: config.projectManagement).joined(separator: ", "))
        return false
    }

    private func describe(_ result: MenuResult) -> String {
        switch result {
        case .clicked: return "нажато"
        case .notFound: return "пункт не найден"
        case .disabled: return "пункт недоступен"
        case .failed(let why): return "ошибка: \(why)"
        }
    }

    // MARK: - Диалог очистки

    private func isCleanUpDialog(_ surface: UISurface) -> Bool {
        guard surface.hasCheckboxes else { return false }
        let okHit = pickButton(in: surface,
                               patterns: config.okButtons,
                               exclude: config.cancelButtons + config.dontSaveButtons)
        let words = ["clean up", "cleanup", "очист"]
        let textHit = ([surface.title] + surface.texts + surface.checkboxes.map(\.label))
            .contains { text in words.contains { Matcher.matches(text, patterns: [$0]) } }
        if surface.checkboxes.count >= 2 && okHit != nil { return true }
        return textHit && okHit != nil
    }

    private func findCleanUpDialog(_ snap: UISnapshot) -> UISurface? {
        for sheet in snap.sheets where isCleanUpDialog(sheet) {
            return sheet
        }
        for var window in snap.windows where window.hasCheckboxes {
            if !isCleanUpDialog(window) {
                _ = bridge.enrichWindow(&window)
            } else {
                return window
            }
            if isCleanUpDialog(window) { return window }
        }
        return nil
    }

    private func waitForCleanUpDialog() async -> UISurface? {
        let deadline = Date().addingTimeInterval(config.dialogTimeout)
        while Date() < deadline {
            if shouldAbort() { return nil }
            let snap = bridge.snapshot()
            if let dialog = findCleanUpDialog(snap) { return dialog }
            if dismissDialogsOnce(snap, context: .opening) { continue }
            await pause(0.4)
        }
        return findCleanUpDialog(bridge.snapshot())
    }

    struct Plan {
        var checkboxes: [UICheckboxInfo] = []
        var labels: [String] = []
        var bytes: Int64 = 0
        /// Удалось ли разобрать хоть один размер из текстов диалога.
        var hasKnownSizes = false
        var hasSomethingToClean: Bool { !checkboxes.isEmpty && bytes > 0 }
    }

    private func inspect(_ dialog: UISurface) -> Plan {
        var plan = Plan()
        plan.checkboxes = dialog.checkboxes
        plan.labels = dialog.checkboxes.map(\.label).filter { !$0.isEmpty }
        var texts = dialog.texts
        texts.append(dialog.title)
        texts.append(contentsOf: plan.labels)
        plan.hasKnownSizes = texts.contains { SizeParser.bytes(from: $0) != nil }
        plan.bytes = SizeParser.sum(in: texts)
        return plan
    }

    private func pressOK(in dialog: UISurface) -> Bool {
        guard let hit = pickButton(in: dialog,
                                   patterns: config.okButtons,
                                   exclude: config.cancelButtons + config.dontSaveButtons) else {
            return false
        }
        log("Нажимаю «\(hit.label)»")
        presses += 1
        return bridge.clickButton(at: hit.index, in: dialog)
    }

    private func pressCancel(in dialog: UISurface) {
        if let hit = pickButton(in: dialog, patterns: config.cancelButtons, exclude: config.okButtons) {
            log("Нажимаю «\(hit.label)»")
            _ = bridge.clickButton(at: hit.index, in: dialog)
        } else {
            log("Кнопка Cancel не найдена — Escape")
            bridge.pressEscape()
        }
    }

    private func waitForCleaningDone(projectURL: URL, dialog: UISurface) async {
        let deadline = Date().addingTimeInterval(config.cleanTimeout)
        var lastSize = Disk.folderSize(projectURL)
        var stable = 0
        var dialogGone = false
        var waited: Double = 0
        while Date() < deadline {
            if shouldAbort() { break }
            let snap = bridge.snapshot()
            if findCleanUpDialog(snap) == nil { dialogGone = true }
            // Сначала закрываем все всплывающие окна (в т.ч. окно со списком
            // удаляемых файлов, которое Logic показывает после OK).
            if dismissDialogsOnce(snap, context: .confirming) {
                stable = 0
                continue
            }
            let modals = modalSurfaces(snap).filter { !isCleanUpDialog($0) }
            let size = Disk.folderSize(projectURL)
            if size == lastSize { stable += 1 } else { stable = 0; lastSize = size }
            if dialogGone && modals.isEmpty && stable >= 2 { return }
            await pause(1.2)
            waited += 1.2
        }
        log("Ожидание завершения очистки истекло (\(Int(waited)) с)")
    }

    // MARK: - Всплывающие окна

    public enum Context {
        case opening
        case confirming
        case closing
    }

    /// Модальные поверхности: sheets + окна с subrole AXDialog.
    func modalSurfaces(_ snap: UISnapshot) -> [UISurface] {
        var list = snap.sheets
        for window in snap.windows {
            var enriched = window
            let dialogLike = isDialogWindow(enriched) || isProjectChooser(enriched) || isCleanupConfirmation(enriched)
            if dialogLike {
                if enriched.buttons.isEmpty || enriched.texts.isEmpty {
                    _ = bridge.enrichWindow(&enriched)
                }
                // Повторная проверка после обогащения (кнопки/тексты могли появиться).
                if isDialogWindow(enriched) || isProjectChooser(enriched) || isCleanupConfirmation(enriched) {
                    list.append(enriched)
                }
            } else if enriched.buttons.isEmpty && !enriched.title.isEmpty {
                // Окна с заголовком, которые мы не классифицировали, могут быть
                // подтверждением очистки (AXStandardWindow с OK/Delete). Дочитываем.
                _ = bridge.enrichWindow(&enriched)
                if isCleanupConfirmation(enriched) {
                    list.append(enriched)
                }
            }
        }
        return list
    }

    private func isDialogWindow(_ surface: UISurface) -> Bool {
        if surface.subrole == "AXDialog" || surface.subrole == "AXSystemDialog" || surface.subrole == "AXSheet" {
            return true
        }
        // Logic показывает подтверждения Clean Up как AXFloatingWindow (OK/Cancel),
        // которые блокируют меню проекта — их нужно обрабатывать как модальные.
        if surface.subrole == "AXFloatingWindow" && surface.buttons.contains(where: { !$0.label.isEmpty }) {
            return true
        }
        // NSAlert и прочие модальные окна могут иметь пустой заголовок —
        // тогда считаем всплывающим окном любой видимый с кнопками.
        guard surface.title.isEmpty else { return false }
        return surface.buttons.contains { !$0.label.isEmpty }
    }

    /// Окно выбора проекта Logic Pro (когда приложение открыто, но проект не выбран).
    private func isProjectChooser(_ surface: UISurface) -> Bool {
        if Matcher.matches(surface.title, patterns: config.chooserPatterns) { return true }
        return surface.texts.contains { text in
            config.chooserPatterns.contains { pattern in Matcher.matches(text, patterns: [pattern]) }
        }
    }

    /// Подтверждение/список файлов при очистке (окно после OK в диалоге Clean Up).
    /// Может быть AXFloatingWindow, AXDialog, sheet или AXStandardWindow с заголовком.
    private func isCleanupConfirmation(_ surface: UISurface) -> Bool {
        let hasConfirm = pickButton(in: surface, patterns: config.okButtons,
                                    exclude: config.cancelButtons + config.dontSaveButtons) != nil
        let hasCancel = pickButton(in: surface, patterns: config.cancelButtons) != nil
        guard hasConfirm && hasCancel else { return false }
        let confirmPatterns = ["clean", "очист", "delet", "удал", "remov", "trash", "корзин",
                               "unused", "неиспольз", "unreferenc", "backup", "резерв",
                               "file", "файл", "audio", "аудио", "selected", "выбран"]
        let allText = ([surface.title] + surface.texts).joined(separator: " ")
        if confirmPatterns.contains(where: { Matcher.matches(allText, patterns: [$0]) }) { return true }
        // Плавающее окно с OK/Cancel после очистки — безопасно подтвердить в нашем контексте.
        if surface.subrole == "AXFloatingWindow" { return true }
        return false
    }

    /// Панель выбора файла (NSOpenPanel) — в batch-режиме её нужно закрыть, не выбирая файл.
    private func isFilePanel(_ surface: UISurface) -> Bool {
        if isSaveDialog(surface) { return false }
        // Окно без читаемых кнопок с типичным заголовком панели открытия — признак NSOpenPanel.
        let clickable = surface.buttons.filter { $0.enabled && !$0.label.isEmpty }
        let title = Matcher.norm(surface.title)
        let openTitles = ["open", "открыть", "locate", "найти файл", "choose", "выбрать файл"]
        let looksLikeOpen = openTitles.contains(where: { title.contains(Matcher.norm($0)) })
        if looksLikeOpen && clickable.isEmpty { return true }
        // Явный маркер системной панели.
        if surface.subrole == "AXSystemDialog" && looksLikeOpen { return true }
        return false
    }

    @discardableResult
    func dismissDialogsOnce(_ snap: UISnapshot, context: Context, preferSave: Bool = false) -> Bool {
        guard presses < maxPresses else { return false }
        for sheet in modalSurfaces(snap) {
            // Окно о недоступных плагинах (PanCake 2 / Pro-DS / Pro-G и т.п.):
            // не ставим плагины, не открываем поиск, просто жмём «Continue»/«OK».
            if isMissingPluginsDialog(sheet) {
                if let hit = pickButton(in: sheet,
                                        patterns: ["continue", "продолжить", "ok", "ок"],
                                        exclude: config.unsafeButtons + config.avoidButtons + config.cancelButtons) {
                    log("Окно отсутствующих плагинов «\(diagnosticTitle(sheet))» → «\(hit.label)»")
                    presses += 1
                    if bridge.clickButton(at: hit.index, in: sheet) { return true }
                } else if let hit = sheet.buttons.first(where: { $0.enabled && !$0.label.isEmpty && !Matcher.matches($0.label, patterns: config.unsafeButtons) && !Matcher.matches($0.label, patterns: config.avoidButtons) }) {
                    log("Окно отсутствующих плагинов «\(diagnosticTitle(sheet))» → «\(hit.label)» (первая безопасная кнопка)")
                    presses += 1
                    if bridge.clickButton(at: hit.index, in: sheet) { return true }
                } else {
                    log("Окно отсутствующих плагинов «\(diagnosticTitle(sheet))» → Escape (нет читаемой кнопки)")
                    presses += 1
                    if bridge.pressEscape() { return true }
                }
            }

            // Диалог Clean Up (опции с чекбоксами) обрабатываем отдельно в основном цикле.
            // Любые другие окна (в т.ч. с чекбоксами-списком файлов после подтверждения)
            // пытаемся закрыть нажатием OK/подтверждения.
            if isCleanUpDialog(sheet) && context == .opening { continue }

            if isSaveDialog(sheet) {
                // После успешной очистки (confirming/preferSave) сохраняем результат.
                // Иначе Save опасен — закрываем без сохранения.
                let saveFirst = (context == .confirming) || preferSave
                if saveFirst, let hit = pickButton(in: sheet, patterns: ["save", "сохранить"],
                                                   exclude: config.dontSaveButtons) {
                    log("Диалог сохранения: «\(hit.label)» (сохранить)")
                    presses += 1
                    if bridge.clickButton(at: hit.index, in: sheet) { return true }
                }
                if let hit = pickButton(in: sheet, patterns: config.dontSaveButtons) {
                    log("Диалог сохранения: «\(hit.label)»")
                    presses += 1
                    if bridge.clickButton(at: hit.index, in: sheet) { return true }
                }
                continue
            }

            // Окно выбора проекта (Choose a Project / Выбор проекта) — просто закрываем.
            if isProjectChooser(sheet) {
                log("Окно выбора проекта: «\(diagnosticTitle(sheet))» → Escape")
                presses += 1
                if bridge.pressEscape() { return true }
                continue
            }

            // Диалог выбора файла (NSOpenPanel) блокирует автоматизацию — закрываем.
            // Появляется, например, после ошибочного нажатия «Locate» при отсутствии аудио.
            if isFilePanel(sheet) {
                log("Диалог выбора файла «\(diagnosticTitle(sheet))» → Escape")
                presses += 1
                if bridge.pressEscape() { return true }
                continue
            }

            // После нажатия OK в Clean Up Logic может показать окно со списком
            // удаляемых файлов/подтверждением — его нужно подтвердить.
            if let hit = pickButton(in: sheet,
                                    patterns: config.okButtons,
                                    exclude: config.cancelButtons + config.dontSaveButtons + config.avoidButtons) {
                log("Окно «\(diagnosticTitle(sheet))» → «\(hit.label)»")
                presses += 1
                if bridge.clickButton(at: hit.index, in: sheet) { return true }
                continue
            }

            if context == .closing,
               pickButton(in: sheet, patterns: ["save", "сохранить"]) == nil,
               let hit = pickButton(in: sheet, patterns: config.cancelButtons) {
                presses += 1
                if bridge.clickButton(at: hit.index, in: sheet) { return true }
            }

            // Незнакомое окно: нажимаем первую безопасную кнопку (например, «Saved»
            // в окне выбора автосохранённой версии после сбоя Logic), избегая Locate/Search.
            if let hit = sheet.buttons.first(where: { button in
                guard button.enabled && !button.label.isEmpty else { return false }
                if Matcher.matches(button.label, patterns: config.unsafeButtons) { return false }
                if Matcher.matches(button.label, patterns: config.avoidButtons) { return false }
                return true
            }) {
                log("Окно «\(diagnosticTitle(sheet))» → «\(hit.label)» (первая безопасная кнопка)")
                presses += 1
                if bridge.clickButton(at: hit.index, in: sheet) { return true }
            }

            // Кнопки недоступны через AX (например, NSOpenPanel) — Escape, чтобы не зависнуть.
            let clickable = sheet.buttons.filter { $0.enabled && !$0.label.isEmpty }
            if clickable.isEmpty && (isDialogWindow(sheet) || sheet.kind == .sheet || isCleanupConfirmation(sheet)) {
                let key = "\(sheet.windowIndex)-\(sheet.sheetIndex)-\(sheet.title)-esc"
                if !unknownDialogLogged.contains(key) {
                    unknownDialogLogged.insert(key)
                    log("Окно «\(diagnosticTitle(sheet))» без читаемых кнопок → Escape")
                }
                presses += 1
                if bridge.pressEscape() { return true }
            }

            let key = "\(sheet.windowIndex)-\(sheet.sheetIndex)-\(sheet.title)"
            if !unknownDialogLogged.contains(key) {
                unknownDialogLogged.insert(key)
                log("Окно без известных кнопок: «\(diagnosticTitle(sheet))» — " +
                    "\(sheet.texts.prefix(5).joined(separator: " | ")) [buttons: \(sheet.buttons.map(\.label).joined(separator: ", "))]")
            }
        }
        return false
    }

    private func dismissDialogs(seconds: Double, context: Context) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if shouldAbort() { return }
            let snap = bridge.snapshot()
            if !dismissDialogsOnce(snap, context: context) {
                await pause(0.35)
            }
        }
    }

    private func diagnosticTitle(_ sheet: UISurface) -> String {
        if !sheet.title.isEmpty { return sheet.title }
        return sheet.texts.first ?? "без названия"
    }

    private func isSaveDialog(_ surface: UISurface) -> Bool {
        let savePatterns = ["save", "сохранить"]
        let hasSave = pickButton(in: surface, patterns: savePatterns) != nil
        let hasDontSave = pickButton(in: surface, patterns: config.dontSaveButtons) != nil
        return hasSave && hasDontSave
    }

    // MARK: - Закрытие

    @discardableResult
    private func closeProject(name: String, shouldSave: Bool = false) async -> Bool {
        // После Cancel диалога окно может на миг исчезнуть из снимка — проверяем несколько раз.
        var visible = false
        for _ in 0..<4 {
            if projectWindow(in: bridge.snapshot(), name: name) != nil {
                visible = true
                break
            }
            await pause(0.4)
        }
        guard visible else { return true }

        // Любое открытое модальное окно (напр. список удаляемых файлов) блокирует меню.
        // Сначала закрываем их, потом шлём команду закрытия проекта.
        let closeDeadline = Date().addingTimeInterval(config.closeTimeout)
        var closeRequested = false
        while Date() < closeDeadline {
            if shouldAbort() { return false }
            let snap = bridge.snapshot()
            if projectWindow(in: snap, name: name) == nil { return true }

            if dismissDialogsOnce(snap, context: .closing, preferSave: shouldSave) {
                closeRequested = false
                await pause(0.3)
                continue
            }

            if !closeRequested {
                bridge.activate()
                log("Закрываю проект: File ▸ Close Project")
                let result = bridge.clickMenu([config.fileMenu, config.closeProject])
                if result != .clicked {
                    log("«Close Project» недоступен (\(describe(result))) — пробую ⌘W")
                    bridge.pressCommandW()
                }
                closeRequested = true
                if LCXDebug.verbose {
                    let titles = bridge.snapshot().surfaces.map { "\($0.kind.rawValue):\($0.title)" }
                    log("DEBUG после Close Project: \(titles.joined(separator: " | "))")
                }
                await pause(0.8)
                continue
            }
            await pause(0.4)
        }
        return projectWindow(in: bridge.snapshot(), name: name) == nil
    }

    // MARK: - Помощники

    private func projectWindow(in snap: UISnapshot, name: String) -> UISurface? {
        let target = Matcher.norm(name)
        return snap.windows.first { window in
            let title = Matcher.norm(window.title)
            guard !title.isEmpty, !target.isEmpty else { return false }
            return title.contains(target) || target.contains(title)
        }
    }

    private func pickButton(in surface: UISurface,
                            patterns: [String],
                            exclude: [String] = [],
                            enabledOnly: Bool = true) -> UIButtonInfo? {
        var best: UIButtonInfo?
        for button in surface.buttons {
            if enabledOnly && !button.enabled { continue }
            let labels = [button.name, button.desc].filter { !$0.isEmpty }
            if !exclude.isEmpty && labels.contains(where: { Matcher.matches($0, patterns: exclude) }) {
                continue
            }
            var exact = false
            var partial = false
            for label in labels {
                if Matcher.exact(label, patterns: patterns) { exact = true; break }
                if Matcher.matches(label, patterns: patterns) { partial = true }
            }
            if exact { return button }
            if partial && best == nil { best = button }
        }
        return best
    }

    private func backup(projectURL: URL) -> Bool {
        let folder = projectURL.deletingLastPathComponent()
            .appendingPathComponent("_LogicCleanUpBackup", isDirectory: true)
        let destination = folder.appendingPathComponent(projectURL.lastPathComponent)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            log("Копия уже существует: \(destination.path)")
            return true
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.copyItem(at: projectURL, to: destination)
            return true
        } catch {
            log("Копирование: \(error.localizedDescription)")
            return false
        }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}
