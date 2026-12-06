import Foundation
import AppKit

public enum Screen {

    /// Заблокирован ли экран (UI-автоматизация в этот момент невозможна).
    public static var isLocked: Bool {
        guard let dictionary = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return false
        }
        if let locked = dictionary["CGSSessionScreenIsLocked"] as? Bool { return locked }
        if let locked = dictionary["CGSSessionScreenIsLocked"] as? NSNumber { return locked.boolValue }
        return false
    }

    /// Есть ли активный графический вход пользователя.
    public static var hasConsoleUser: Bool {
        guard let dictionary = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return false
        }
        if let onConsole = dictionary["kCGSSessionOnConsoleKey"] as? Bool { return onConsole }
        if let onConsole = dictionary["kCGSSessionOnConsoleKey"] as? NSNumber { return onConsole.boolValue }
        return false
    }
}
