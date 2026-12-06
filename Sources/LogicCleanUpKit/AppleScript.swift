import Foundation
import AppKit

/// Выполнение AppleScript (System Events) в процессе приложения.
/// NSAppleScript можно вызывать только из главного потока.
@MainActor
public final class AppleScriptRunner {

    public struct Result {
        public let value: String?
        public let error: String?
        public let errorNumber: Int
        public var ok: Bool { error == nil }
    }

    private var cache: [String: NSAppleScript] = [:]

    public init() {}

    public func run(_ source: String) -> Result {
        if ProcessInfo.processInfo.environment["LCX_SCRIPT"] != nil {
            FileHandle.standardError.write(("--- SCRIPT ---\n" + source + "\n--- END ---\n").data(using: .utf8)!)
        }
        let script: NSAppleScript
        if let cached = cache[source] {
            script = cached
        } else {
            guard let compiled = NSAppleScript(source: source) else {
                return Result(value: nil, error: "не удалось создать скрипт", errorNumber: -1)
            }
            var compileError: NSDictionary?
            compiled.compileAndReturnError(&compileError)
            cache[source] = compiled
            script = compiled
        }

        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let number = (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? 0
            let message = (errorInfo[NSAppleScript.errorMessage] as? String) ?? "\(errorInfo)"
            return Result(value: nil, error: message, errorNumber: number)
        }
        return Result(value: descriptor.stringValue, error: nil, errorNumber: 0)
    }
}

public enum ASLiteral {
    /// Экранирование строки для подстановки в литерал AppleScript.
    public static func string(_ value: String) -> String {
        var escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        escaped = escaped.replacingOccurrences(of: "\n", with: " ")
        escaped = escaped.replacingOccurrences(of: "\r", with: " ")
        return "\"\(escaped)\""
    }

    public static func list(_ values: [String]) -> String {
        "{" + values.map { string($0) }.joined(separator: ", ") + "}"
    }
}
