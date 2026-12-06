import Foundation
import AppKit
import CoreGraphics

public enum MenuResult: Equatable {
    case clicked
    case notFound
    case disabled
    case failed(String)
}

public struct UIButtonInfo {
    public var index: Int
    public var name: String
    public var desc: String
    public var enabled: Bool
    public var label: String { !name.isEmpty ? name : desc }
}

public struct UICheckboxInfo {
    public var index: Int
    public var name: String
    public var desc: String
    public var value: Int
    public var enabled: Bool
    public var label: String { !name.isEmpty ? name : desc }
    public var isOn: Bool { value != 0 }
}

public struct UISurface {
    public enum Kind: String {
        case window
        case sheet
    }
    public var kind: Kind
    public var windowIndex: Int
    public var sheetIndex: Int
    public var title: String
    public var subrole: String = ""
    public var buttons: [UIButtonInfo] = []
    public var checkboxes: [UICheckboxInfo] = []
    public var texts: [String] = []

    public var path: String {
        kind == .sheet ? "sheet \(sheetIndex) of window \(windowIndex)" : "window \(windowIndex)"
    }
    public var hasCheckboxes: Bool { !checkboxes.isEmpty }

    public func buttonLabel(_ info: UIButtonInfo) -> String { info.label }
}

public struct UISnapshot {
    public var frontmost: Bool = false
    public var surfaces: [UISurface] = []

    public var windows: [UISurface] { surfaces.filter { $0.kind == .window } }
    public var sheets: [UISurface] { surfaces.filter { $0.kind == .sheet } }
}

/// Доступ к интерфейсу Logic Pro через System Events.
@MainActor
public final class UIBridge {

    public let processName: String
    public var log: (String) -> Void
    private let runner = AppleScriptRunner()

    private static let fs = "\u{1F}"
    private static let rs = "\u{1E}"

    public init(processName: String = "Logic Pro", log: @escaping (String) -> Void = { _ in }) {
        self.processName = processName
        self.log = log
    }

    // MARK: - Снимок интерфейса

    private var snapshotSource: String {
        let p = ASLiteral.string(processName)
        return """
        with timeout of 30 seconds
            tell application "System Events"
                tell process \(p)
                    set fs to (ASCII character 31)
                    set rs to (ASCII character 30)
                    set out to ""
                    set wi to 0
                    repeat with w in windows
                        set wi to wi + 1
                        set wn to ""
                        try
                            set wn to (name of w) as text
                        end try
                        set ws to ""
                        try
                            set ws to (subrole of w) as text
                        end try
                        set out to out & "W" & fs & wi & fs & wn & fs & ws & rs
                        set ci to 0
                        repeat with c in checkboxes of w
                            set ci to ci + 1
                            set cn to ""
                            try
                                set cn to (name of c) as text
                            end try
                            set cd to ""
                            try
                                set cd to (description of c) as text
                            end try
                            set cv to 0
                            try
                                set cv to (value of c) as integer
                            end try
                            set ce to true
                            try
                                set ce to (enabled of c)
                            end try
                            set out to out & "C" & fs & wi & fs & 0 & fs & ci & fs & cn & fs & cd & fs & cv & fs & ce & rs
                        end repeat
                        set si to 0
                        repeat with s in sheets of w
                            set si to si + 1
                            set sn to ""
                            try
                                set sn to (name of s) as text
                            end try
                            set out to out & "S" & fs & wi & fs & si & fs & sn & rs
                            set bi to 0
                            repeat with b in buttons of s
                                set bi to bi + 1
                                set bn to ""
                                try
                                    set bn to (name of b) as text
                                end try
                                set bd to ""
                                try
                                    set bd to (description of b) as text
                                end try
                                set be to true
                                try
                                    set be to (enabled of b)
                                end try
                                set out to out & "B" & fs & wi & fs & si & fs & bi & fs & bn & fs & bd & fs & be & rs
                            end repeat
                            set ci to 0
                            repeat with c in checkboxes of s
                                set ci to ci + 1
                                set cn to ""
                                try
                                    set cn to (name of c) as text
                                end try
                                set cd to ""
                                try
                                    set cd to (description of c) as text
                                end try
                                set cv to 0
                                try
                                    set cv to (value of c) as integer
                                end try
                                set ce to true
                                try
                                    set ce to (enabled of c)
                                end try
                                set out to out & "C" & fs & wi & fs & si & fs & ci & fs & cn & fs & cd & fs & cv & fs & ce & rs
                            end repeat
                            repeat with t in static texts of s
                                set tv to ""
                                try
                                    set tv to (value of t) as text
                                end try
                                set out to out & "T" & fs & wi & fs & si & fs & tv & rs
                            end repeat
                        end repeat
                    end repeat
                    set fr to false
                    try
                        set fr to frontmost
                    end try
                    set out to out & "F" & fs & fr & rs
                    return out
                end tell
            end tell
        end timeout
        """
    }

    public func snapshot() -> UISnapshot {
        var snap = UISnapshot()
        let result = runner.run(snapshotSource)
        guard let text = result.value else {
            // Не спамим лог ошибкой на каждый снимок и не останавливаем процесс.
            // Если System Events не отдаёт дерево (например, нет доступа), возвращаем пустой снимок.
            return snap
        }

        var order: [String] = []
        var byPath: [String: UISurface] = [:]

        for record in text.split(separator: Character(Self.rs), omittingEmptySubsequences: true) {
            let fields = record.split(separator: Character(Self.fs), omittingEmptySubsequences: false).map(String.init)
            guard let kind = fields.first else { continue }
            switch kind {
            case "W":
                guard fields.count >= 4, let wi = Int(fields[1]) else { continue }
                var surface = UISurface(kind: .window, windowIndex: wi, sheetIndex: 0,
                                        title: fields[2], subrole: fields[3])
                surface.buttons = []
                surface.texts = []
                let key = "w-\(wi)"
                byPath[key] = surface
                order.append(key)
            case "S":
                guard fields.count >= 4, let wi = Int(fields[1]), let si = Int(fields[2]) else { continue }
                let surface = UISurface(kind: .sheet, windowIndex: wi, sheetIndex: si, title: fields[3])
                let key = "s-\(wi)-\(si)"
                byPath[key] = surface
                order.append(key)
            case "B":
                guard fields.count >= 7, let wi = Int(fields[1]), let si = Int(fields[2]), let bi = Int(fields[3]) else { continue }
                let key = si == 0 ? "w-\(wi)" : "s-\(wi)-\(si)"
                byPath[key]?.buttons.append(UIButtonInfo(index: bi, name: fields[4],
                                                         desc: fields[5], enabled: fields[6] == "true"))
            case "C":
                guard fields.count >= 8, let wi = Int(fields[1]), let si = Int(fields[2]), let ci = Int(fields[3]) else { continue }
                let key = si == 0 ? "w-\(wi)" : "s-\(wi)-\(si)"
                byPath[key]?.checkboxes.append(UICheckboxInfo(index: ci, name: fields[4], desc: fields[5],
                                                              value: Int(fields[6]) ?? 0, enabled: fields[7] == "true"))
            case "T":
                guard fields.count >= 4, let wi = Int(fields[1]), let si = Int(fields[2]) else { continue }
                let key = si == 0 ? "w-\(wi)" : "s-\(wi)-\(si)"
                byPath[key]?.texts.append(fields[3])
            case "F":
                snap.frontmost = (fields.count > 1 && fields[1] == "true")
            default:
                continue
            }
        }

        snap.surfaces = order.compactMap { byPath[$0] }
        snap.surfaces.sort { a, b in
            if a.windowIndex != b.windowIndex { return a.windowIndex < b.windowIndex }
            return a.sheetIndex < b.sheetIndex
        }
        return snap
    }

    /// Дочитывает кнопки и тексты обычного окна (для диалогов, которые не являются sheet).
    public func enrichWindow(_ surface: inout UISurface) -> Bool {
        let p = ASLiteral.string(processName)
        let index = surface.windowIndex
        let source = """
        with timeout of 30 seconds
            tell application "System Events"
                tell process \(p)
                    set fs to (ASCII character 31)
                    set rs to (ASCII character 30)
                    set out to ""
                    set wi to \(index)
                    set bi to 0
                    repeat with b in buttons of window wi
                        set bi to bi + 1
                        set bn to ""
                        try
                            set bn to (name of b) as text
                        end try
                        set bd to ""
                        try
                            set bd to (description of b) as text
                        end try
                        set be to true
                        try
                            set be to (enabled of b)
                        end try
                        set out to out & "B" & fs & bi & fs & bn & fs & bd & fs & be & rs
                    end repeat
                    repeat with t in static texts of window wi
                        set tv to ""
                        try
                            set tv to (value of t) as text
                        end try
                        set out to out & "T" & fs & tv & rs
                    end repeat
                    return out
                end tell
            end tell
        end timeout
        """
        let result = runner.run(source)
        guard let text = result.value else { return false }
        surface.buttons = []
        surface.texts = []
        for record in text.split(separator: Character(Self.rs), omittingEmptySubsequences: true) {
            let fields = record.split(separator: Character(Self.fs), omittingEmptySubsequences: false).map(String.init)
            guard let kind = fields.first else { continue }
            if kind == "B", fields.count >= 5, let bi = Int(fields[1]) {
                surface.buttons.append(UIButtonInfo(index: bi, name: fields[2], desc: fields[3],
                                                    enabled: fields[4] == "true"))
            } else if kind == "T", fields.count >= 2 {
                surface.texts.append(fields[1])
            }
        }
        return true
    }

    // MARK: - Действия с окнами

    @discardableResult
    public func activate() -> Bool {
        let p = ASLiteral.string(processName)
        let source = """
        tell application "System Events"
            tell process \(p)
                set frontmost to true
            end tell
        end tell
        return "OK"
        """
        for _ in 0..<3 {
            _ = runner.run(source)
            usleep(250_000)
            let check = runner.run("""
            tell application "System Events"
                tell process \(p)
                    return (frontmost as text)
                end tell
            end tell
            """)
            if (check.value as NSString?)?.boolValue == true { return true }
        }
        return false
    }

    @discardableResult
    public func clickButton(at index: Int, in surface: UISurface) -> Bool {
        let p = ASLiteral.string(processName)
        let result = runner.run("""
        with timeout of 20 seconds
            tell application "System Events"
                tell process \(p)
                    try
                        set target to button \(index) of \(surface.path)
                    on error errMsg
                        return "ERR:" & errMsg
                    end try
                    set en to true
                    try
                        set en to (enabled of target)
                    end try
                    if en is false then return "DISABLED"
                    click target
                    return "OK"
                end tell
            end tell
        end timeout
        """)
        if let value = result.value, value != "OK" {
            log("Кнопка \(index) в \(surface.path): \(value)")
        }
        if !result.ok, let error = result.error {
            log("Клик: \(error)")
        }
        return result.value == "OK"
    }

    @discardableResult
    public func setCheckbox(_ box: UICheckboxInfo, in surface: UISurface, on: Bool) -> Bool {
        let p = ASLiteral.string(processName)
        let target = on ? 1 : 0
        let result = runner.run("""
        with timeout of 20 seconds
            tell application "System Events"
                tell process \(p)
                    try
                        set target to checkbox \(box.index) of \(surface.path)
                    on error errMsg
                        return "ERR:" & errMsg
                    end try
                    try
                        set value of target to \(target)
                    on error errMsg
                        return "ERR:" & errMsg
                    end try
                    return "OK"
                end tell
            end tell
        end timeout
        """)
        if !result.ok, let error = result.error {
            log("Чекбокс \(box.index): \(error)")
        }
        return result.value == "OK"
    }

    @discardableResult
    public func pressCommandW() -> Bool {
        let p = ASLiteral.string(processName)
        let result = runner.run("""
        tell application "System Events"
            tell process \(p)
                set frontmost to true
                key code 13 using command down
            end tell
        end tell
        return "OK"
        """)
        return result.ok
    }

    @discardableResult
    public func pressEscape() -> Bool {
        let p = ASLiteral.string(processName)
        let result = runner.run("""
        tell application "System Events"
            tell process \(p)
                key code 53
            end tell
        end tell
        return "OK"
        """)
        return result.ok
    }

    // MARK: - Меню

    /// Рамка пункта меню, найденного по шаблонам, в экранных координатах.
    private struct MenuFrame {
        var index: Int
        var rect: CGRect
        var enabled: Bool
        var center: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
    }

    /// Ищет пункт в контейнере меню и возвращает его индекс, рамку и доступность.
    /// Контейнер должен быть уже открыт, иначе позиции пунктов не определены.
    private func menuFrame(container: String, patterns: [String]) -> MenuFrame? {
        let p = ASLiteral.string(processName)
        let source = """
        with timeout of 20 seconds
            tell application "System Events"
                tell process \(p)
                    set fs to (ASCII character 31)
                    set pl to \(ASLiteral.list(patterns))
                    set itemsList to \(container)
                    set found to missing value
                    set idx to 0
                    -- сначала шаблоны в порядке приоритета, потом пункты меню
                    repeat with pat in pl
                        set n to 0
                        repeat with candidate in itemsList
                            set n to n + 1
                            set nm to ""
                            try
                                set nm to (name of candidate) as text
                            end try
                            set ds to ""
                            try
                                set ds to (description of candidate) as text
                            end try
                            ignoring case
                                if nm contains (pat as text) or ds contains (pat as text) then
                                    set found to candidate
                                    set idx to n
                                    exit repeat
                                end if
                            end ignoring
                        end repeat
                        if found is not missing value then exit repeat
                    end repeat
                    if found is missing value then return "NONE"
                    set px to 0
                    set py to 0
                    set sw to 0
                    set sh to 0
                    try
                        set {px, py} to position of found
                        set {sw, sh} to size of found
                    on error
                        return "NOPOS"
                    end try
                    if sw is 0 or sh is 0 then return "NOPOS"
                    set en to true
                    try
                        set en to (enabled of found)
                    end try
                    return (idx as text) & fs & (px as text) & fs & (py as text) & fs & (sw as text) & fs & (sh as text) & fs & (en as text)
                end tell
            end tell
        end timeout
        """
        guard let text = runner.run(source).value else { return nil }
        let fields = text.split(separator: Character(Self.fs), omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 6,
              let index = Int(fields[0]),
              let x = Double(fields[1]), let y = Double(fields[2]),
              let w = Double(fields[3]), let h = Double(fields[4]) else { return nil }
        return MenuFrame(index: index,
                         rect: CGRect(x: x, y: y, width: w, height: h),
                         enabled: fields[5] == "true")
    }

    /// Настоящий щелчок мышью (Logic не принимает AXPress по пунктам меню:
    /// от него приложение виснет в цикле отслеживания меню).
    private func mouseClick(_ point: CGPoint) {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(120_000)
        CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(60_000)
        CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(100_000)
    }

    /// Нажимает пункт меню по списку шаблонов (2 или 3 уровня) настоящим щелчком мыши.
    public func clickMenu(_ path: [[String]]) -> MenuResult {
        guard (2...3).contains(path.count) else { return .failed("нужно 2 или 3 уровня") }

        for attempt in 0..<2 {
            if attempt > 0 {
                _ = pressEscape()
                usleep(300_000)
            }
            _ = activate()
            usleep(350_000)

            guard let top = menuFrame(container: "menu bar items of menu bar 1", patterns: path[0]) else {
                return .notFound
            }
            mouseClick(top.center)
            usleep(400_000)

            guard let second = menuFrame(container: "menu items of menu 1 of menu bar item \(top.index) of menu bar 1",
                                         patterns: path[1]) else {
                continue
            }
            if path.count == 2 {
                guard second.enabled else {
                    _ = pressEscape()
                    return .disabled
                }
                mouseClick(second.center)
                return .clicked
            }

            mouseClick(second.center)
            usleep(450_000)

            guard let third = menuFrame(container: "menu items of menu 1 of menu item \(second.index) of menu 1 of menu bar item \(top.index) of menu bar 1",
                                        patterns: path[2]) else {
                _ = pressEscape()
                return .notFound
            }
            guard third.enabled else {
                _ = pressEscape()
                return .disabled
            }
            mouseClick(third.center)
            return .clicked
        }

        _ = pressEscape()
        return .notFound
    }

    /// Возвращает список названий пунктов меню верхнего уровня (для диагностики).
    public func menuBarItemNames() -> [String] {
        let p = ASLiteral.string(processName)
        let result = runner.run("""
        tell application "System Events"
            tell process \(p)
                set out to ""
                set fs to (ASCII character 31)
                repeat with m in menu bar items of menu bar 1
                    set nm to ""
                    try
                        set nm to (name of m) as text
                    end try
                    set out to out & nm & fs
                end repeat
                return out
            end tell
        end tell
        """)
        guard let text = result.value else { return [] }
        return text.split(separator: Character(Self.fs)).map(String.init).filter { !$0.isEmpty }
    }

    /// Перечисляет пункты меню (top) и вложенного подменю (parent), если указан.
    public func menuItemNames(top: [String], parent: [String]? = nil) -> [String] {
        _ = activate()
        usleep(300_000)
        guard let topItem = menuFrame(container: "menu bar items of menu bar 1", patterns: top) else {
            return ["NO_TOP"]
        }
        mouseClick(topItem.center)
        usleep(400_000)

        var container = "menu items of menu 1 of menu bar item \(topItem.index) of menu bar 1"
        if let parent {
            guard let parentItem = menuFrame(container: container, patterns: parent) else {
                _ = pressEscape()
                return ["NO_ITEM"]
            }
            mouseClick(parentItem.center)
            usleep(450_000)
            container = "menu items of menu 1 of menu item \(parentItem.index) of menu 1 of menu bar item \(topItem.index) of menu bar 1"
        }

        let p = ASLiteral.string(processName)
        let result = runner.run("""
        tell application "System Events"
            tell process \(p)
                set fs to (ASCII character 31)
                set out to ""
                repeat with mi in \(container)
                    set nm to ""
                    try
                        set nm to (name of mi) as text
                    end try
                    set out to out & nm & fs
                end repeat
                return out
            end tell
        end tell
        """)
        _ = pressEscape()
        guard let text = result.value else { return [] }
        return text.split(separator: Character(Self.fs)).map(String.init).filter { !$0.isEmpty }
    }

    // MARK: - Диагностика

    public func dumpSurface(_ surface: UISurface, lines: inout [String]) {
        lines.append("[\(surface.kind.rawValue)] \(surface.path) title=\"\(surface.title)\" subrole=\"\(surface.subrole)\"")
        for b in surface.buttons {
            lines.append("   button \(b.index): \"\(b.name)\" desc=\"\(b.desc)\" enabled=\(b.enabled)")
        }
        for c in surface.checkboxes {
            lines.append("   checkbox \(c.index): \"\(c.name)\" desc=\"\(c.desc)\" value=\(c.value) enabled=\(c.enabled)")
        }
        for t in surface.texts.prefix(80) {
            lines.append("   text: \(t)")
        }
    }
}
