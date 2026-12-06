import Foundation
import AppKit
import LogicCleanUpKit

func printUsage() {
    print("""
    lcx — утилита Logic CleanUp

      lcx check                     разрешения + состояние Logic Pro
      lcx menus                     пункты меню Logic Pro (File, Project Management)
      lcx dump [--all]              снимок окон, диалогов, кнопок и чекбоксов
      lcx run <папка> [--dry-run] [--limit N]
                                    прогон очистки без интерфейса
    """)
}

let args = Array(CommandLine.arguments.dropFirst())
func value(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

if args.isEmpty || args.contains("-h") || args.contains("--help") || args.first == "help" {
    printUsage()
    exit(args.isEmpty ? 1 : 0)
}
let command = args[0]

let formatter = DateFormatter()
formatter.dateFormat = "HH:mm:ss"
let log: (String) -> Void = { text in
    print("[\(formatter.string(from: Date()))] \(text)")
}

switch command {
case "check":
    let status = Permissions.check()
    print("Accessibility: \(status.accessibility ? "да" : "нет")")
    print("Automation (System Events): \(status.automation ? "да" : "нет")")
    if let error = status.automationError { print("  ошибка: \(error)") }
    print("Logic Pro: \(LogicApp.isRunning ? "запущен (pid \(LogicApp.pid ?? 0))" : "не запущен")")
    print("Экран заблокирован: \(Screen.isLocked ? "да (автоматизация невозможна)" : "нет")")
    if !status.message.isEmpty { print(status.message) }

case "menus":
    let bridge = UIBridge(processName: "Logic Pro", log: log)
    let config = Config.load()
    print("Верхнее меню: " + bridge.menuBarItemNames().joined(separator: " | "))
    print("File: " + bridge.menuItemNames(top: config.fileMenu).joined(separator: " | "))
    print("Project Management: " + bridge.menuItemNames(top: config.fileMenu,
                                                        parent: config.projectManagement).joined(separator: " | "))

case "dump":
    let bridge = UIBridge(processName: "Logic Pro", log: log)
    let snap = bridge.snapshot()
    print("frontmost: \(snap.frontmost), поверхностей: \(snap.surfaces.count)")
    var lines: [String] = []
    for surface in snap.surfaces {
        var copy = surface
        if surface.kind == .window, surface.hasCheckboxes || args.contains("--all") {
            _ = bridge.enrichWindow(&copy)
        }
        bridge.dumpSurface(copy, lines: &lines)
    }
    print(lines.joined(separator: "\n"))

case "run":
    guard let folderArg = args.dropFirst().first(where: { !$0.hasPrefix("--") }) else {
        printUsage(); exit(1)
    }
    let folder = URL(fileURLWithPath: (folderArg as NSString).expandingTildeInPath)
    let dryRun = args.contains("--dry-run")
    let limit = value("--limit").flatMap { Int($0) }
    var projects = ProjectScanner.projects(in: folder)
    if let limit { projects = Array(projects.prefix(limit)) }
    guard !projects.isEmpty else { print("В папке нет .logicx"); exit(1) }

    let config = Config.load()
    let startedAt = Date()
    let runner = Runner(config: config, dryRun: dryRun, log: log)
    let results = await runner.run(projects: projects)
    let rows = results.map { url, result -> ReportRow in
        let name = url.deletingPathExtension().lastPathComponent
        let status: String
        switch result.outcome {
        case .cleaned(let freed, let files): status = "очищен (−\(Fmt.bytes(freed)), файлов \(files))"
        case .nothingToClean: status = "нечего чистить"
        case .dryRun(let planned): status = "пробный прогон (в диалоге \(Fmt.bytes(planned)))"
        case .skipped(let why): status = "пропущен: \(why)"
        case .failed(let why): status = "ошибка: \(why)"
        }
        return ReportRow(name: name,
                         path: url.path,
                         beforeBytes: result.before.bytes,
                         afterBytes: result.after.bytes,
                         freedBytes: max(0, result.before.bytes - result.after.bytes),
                         filesBefore: result.before.files,
                         filesAfter: result.after.files,
                         status: status)
    }
    if let report = Report.write(rows: rows,
                                 folder: folder.path,
                                 dryRun: dryRun,
                                 startedAt: startedAt,
                                 finishedAt: Date()) {
        print("Отчёт: \(report.path)")
    }
    let freed = rows.reduce(Int64(0)) { $0 + $1.freedBytes }
    print("Итого освобождено: \(Fmt.bytes(freed))")

default:
    printUsage()
    exit(1)
}
