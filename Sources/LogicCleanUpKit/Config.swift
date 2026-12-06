import Foundation

/// Настройки автоматизации. Лежат в
/// ~/Library/Application Support/LogicCleanUp/config.json
/// и правятся вручную, если Logic поменяет названия пунктов меню.
public struct Config {

    // Путь в меню: File -> Project Management -> Clean Up…
    public var fileMenu: [String] = ["file", "файл"]
    public var projectManagement: [String] = ["project management", "управление проектом", "управление проектами"]
    public var cleanUp: [String] = ["clean up", "очистить", "очистка"]

    public var closeProject: [String] = ["close project", "закрыть проект", "close", "закрыть"]

    // Кнопки подтверждения (никогда не «Save»/«Сохранить»).
    // «Skip/Skip All/Пропустить» — безопасный выбор при отсутствии файлов/плагинов в batch-режиме.
    public var okButtons: [String] = ["ok", "ок", "continue", "продолжить",
                                      "delete", "удалить", "yes", "да",
                                      "skip all", "пропустить все", "skip", "пропустить",
                                      "open", "открыть", "replace", "заменить"]

    public var cancelButtons: [String] = ["cancel", "отмена", "no", "нет"]
    public var dontSaveButtons: [String] = ["don't save", "dont save", "do not save",
                                            "не сохранять", "без сохранения", "не сохранить"]

    /// Кнопки, которые нельзя нажимать «на всякий случай» в незнакомом окне.
    public var unsafeButtons: [String] = ["quit", "выход", "закрыть logic", "delete", "удалить",
                                          "erase", "стереть", "remove", "save", "сохранить",
                                          "overwrite", "заменить", "replace", "discard", "отменить всё"]

    /// Кнопки, открывающие интерактивный выбор файла/поиск — в batch-режиме блокируют автоматизацию.
    public var avoidButtons: [String] = ["locate", "найти", "найти...", "search", "поиск",
                                         "browse", "обзор", "choose", "выбрать"]

    public var nothingPatterns: [String] = ["no files", "nothing to clean", "нет файлов",
                                            "нечего очищать", "no unused"]

    // Окна выбора проекта (пустой Logic Pro → «Choose a Project»).
    public var chooserPatterns: [String] = ["choose a project", "выбор проекта",
                                            "выберите проект", "браузер проектов"]

    // Таймауты в секундах.
    public var openTimeout: Double = 300
    public var menuTimeout: Double = 90
    public var dialogTimeout: Double = 60
    public var cleanTimeout: Double = 900
    public var closeTimeout: Double = 45
    public var settle: Double = 2.5

    /// Не нажимать OK в диалоге очистки (пробный прогон). Дублирует галочку в UI.
    public var dryRun: Bool = false

    /// Нажимать OK, даже если не удалось разобрать размеры в диалоге.
    public var forceCleanWhenSizeUnknown: Bool = false

    /// Делать резервную копию проекта перед очисткой (в подпапку _LogicCleanUpBackup).
    public var makeBackup: Bool = false

    /// Сколько ждать между проектами.
    public var pauseBetweenProjects: Double = 1.0

    /// Завершать Logic Pro после окончания обработки всех проектов.
    public var quitLogicAfterRun: Bool = true

    public static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LogicCleanUp", isDirectory: true)
    }

    public static var configURL: URL { supportDir.appendingPathComponent("config.json") }

    public init() {}

    public static func load() -> Config {
        var cfg = Config()
        guard let data = try? Data(contentsOf: configURL),
              let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            cfg.save()   // создаём файл с настройками по умолчанию
            return cfg
        }
        func str(_ key: String, _ fallback: [String]) -> [String] {
            guard let v = raw[key] as? [String], !v.isEmpty else { return fallback }
            return v
        }
        func num(_ key: String, _ fallback: Double) -> Double {
            if let v = raw[key] as? NSNumber { return v.doubleValue }
            if let v = raw[key] as? Double { return v }
            return fallback
        }
        func flag(_ key: String, _ fallback: Bool) -> Bool {
            if let v = raw[key] as? NSNumber { return v.boolValue }
            if let v = raw[key] as? Bool { return v }
            return fallback
        }
        cfg.fileMenu = str("fileMenu", cfg.fileMenu)
        cfg.projectManagement = str("projectManagement", cfg.projectManagement)
        cfg.cleanUp = str("cleanUp", cfg.cleanUp)
        cfg.closeProject = str("closeProject", cfg.closeProject)
        cfg.okButtons = str("okButtons", cfg.okButtons)
        cfg.cancelButtons = str("cancelButtons", cfg.cancelButtons)
        cfg.dontSaveButtons = str("dontSaveButtons", cfg.dontSaveButtons)
        cfg.unsafeButtons = str("unsafeButtons", cfg.unsafeButtons)
        cfg.avoidButtons = str("avoidButtons", cfg.avoidButtons)
        cfg.nothingPatterns = str("nothingPatterns", cfg.nothingPatterns)
        cfg.chooserPatterns = str("chooserPatterns", cfg.chooserPatterns)
        cfg.openTimeout = num("openTimeout", cfg.openTimeout)
        cfg.menuTimeout = num("menuTimeout", cfg.menuTimeout)
        cfg.dialogTimeout = num("dialogTimeout", cfg.dialogTimeout)
        cfg.cleanTimeout = num("cleanTimeout", cfg.cleanTimeout)
        cfg.closeTimeout = num("closeTimeout", cfg.closeTimeout)
        cfg.settle = num("settle", cfg.settle)
        cfg.dryRun = flag("dryRun", cfg.dryRun)
        cfg.forceCleanWhenSizeUnknown = flag("forceCleanWhenSizeUnknown", cfg.forceCleanWhenSizeUnknown)
        cfg.makeBackup = flag("makeBackup", cfg.makeBackup)
        cfg.pauseBetweenProjects = num("pauseBetweenProjects", cfg.pauseBetweenProjects)
        cfg.quitLogicAfterRun = flag("quitLogicAfterRun", cfg.quitLogicAfterRun)
        return cfg
    }

    public func save() {
        let raw: [String: Any] = [
            "fileMenu": fileMenu,
            "projectManagement": projectManagement,
            "cleanUp": cleanUp,
            "closeProject": closeProject,
            "okButtons": okButtons,
            "cancelButtons": cancelButtons,
            "dontSaveButtons": dontSaveButtons,
            "unsafeButtons": unsafeButtons,
            "avoidButtons": avoidButtons,
            "nothingPatterns": nothingPatterns,
            "chooserPatterns": chooserPatterns,
            "openTimeout": openTimeout,
            "menuTimeout": menuTimeout,
            "dialogTimeout": dialogTimeout,
            "cleanTimeout": cleanTimeout,
            "closeTimeout": closeTimeout,
            "settle": settle,
            "dryRun": dryRun,
            "forceCleanWhenSizeUnknown": forceCleanWhenSizeUnknown,
            "makeBackup": makeBackup,
            "pauseBetweenProjects": pauseBetweenProjects,
            "quitLogicAfterRun": quitLogicAfterRun,
        ]
        do {
            try FileManager.default.createDirectory(at: Config.supportDir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: raw,
                                                  options: [.prettyPrinted, .sortedKeys])
            try data.write(to: Config.configURL, options: .atomic)
        } catch {
            NSLog("LogicCleanUp: не удалось сохранить config: \(error)")
        }
    }
}
