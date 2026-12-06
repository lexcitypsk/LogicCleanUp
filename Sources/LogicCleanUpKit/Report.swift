import Foundation

public struct ReportRow {
    public let name: String
    public let path: String
    public let beforeBytes: Int64
    public let afterBytes: Int64
    public let freedBytes: Int64
    public let filesBefore: Int
    public let filesAfter: Int
    public let status: String

    public init(name: String, path: String, beforeBytes: Int64, afterBytes: Int64,
                freedBytes: Int64, filesBefore: Int, filesAfter: Int, status: String) {
        self.name = name
        self.path = path
        self.beforeBytes = beforeBytes
        self.afterBytes = afterBytes
        self.freedBytes = freedBytes
        self.filesBefore = filesBefore
        self.filesAfter = filesAfter
        self.status = status
    }
}

public enum Report {

    public static var reportsDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("LogicCleanUp", isDirectory: true)
    }

    @discardableResult
    public static func write(rows: [ReportRow],
                             folder: String,
                             dryRun: Bool,
                             startedAt: Date,
                             finishedAt: Date) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: reportsDir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let stamp = formatter.string(from: finishedAt)
        let mdURL = reportsDir.appendingPathComponent("отчёт \(stamp).md")
        let csvURL = reportsDir.appendingPathComponent("отчёт \(stamp).csv")

        let freed = rows.reduce(Int64(0)) { $0 + max(0, $1.freedBytes) }
        let files = rows.reduce(0) { $0 + max(0, $1.filesBefore - $1.filesAfter) }
        let cleaned = rows.filter { $0.status.hasPrefix("очищен") }.count
        let errors = rows.filter { $0.status.hasPrefix("ошибка") }.count

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "dd.MM.yyyy HH:mm:ss"

        var md = ""
        md += "# Logic CleanUp — отчёт\n\n"
        md += "- Дата: \(dateFormatter.string(from: finishedAt))\n"
        md += "- Папка: `\(folder)`\n"
        md += "- Режим: \(dryRun ? "пробный прогон (без удаления)" : "очистка")\n"
        md += "- Длительность: \(Fmt.duration(finishedAt.timeIntervalSince(startedAt)))\n\n"
        md += "## Итого\n\n"
        md += "- Очищено проектов: **\(cleaned)** из \(rows.count)\n"
        md += "- Освобождено: **\(Fmt.bytes(freed))**\n"
        md += "- Удалено файлов: **\(Fmt.files(files))**\n"
        if errors > 0 { md += "- Ошибок: **\(errors)**\n" }
        md += "\n## Проекты\n\n"
        md += "| Проект | Было | Стало | Освобождено | Файлов | Статус |\n"
        md += "|---|---:|---:|---:|---:|---|\n"
        for row in rows {
            let name = row.name.replacingOccurrences(of: "|", with: "\\|")
            md += "| \(name) | \(Fmt.bytes(row.beforeBytes)) | \(Fmt.bytes(row.afterBytes)) "
            md += "| \(Fmt.bytes(max(0, row.freedBytes))) | \(Fmt.files(max(0, row.filesBefore - row.filesAfter))) "
            md += "| \(row.status) |\n"
        }

        var csv = "Проект;Путь;Было (байт);Стало (байт);Освобождено (байт);Файлов было;Файлов стало;Статус\n"
        for row in rows {
            let name = row.name.replacingOccurrences(of: ";", with: ",")
            let path = row.path.replacingOccurrences(of: ";", with: ",")
            csv += "\(name);\(path);\(row.beforeBytes);\(row.afterBytes);\(max(0, row.freedBytes));"
            csv += "\(row.filesBefore);\(row.filesAfter);\(row.status)\n"
        }

        do {
            try md.write(to: mdURL, atomically: true, encoding: .utf8)
            try csv.write(to: csvURL, atomically: true, encoding: .utf8)
            return mdURL
        } catch {
            NSLog("LogicCleanUp: не удалось записать отчёт: \(error)")
            return nil
        }
    }
}
