import Foundation

/// Нечёткое сопоставление подписей UI с шаблонами (без учёта регистра,
/// диакритики, многоточий и лишних пробелов).
public enum Matcher {

    public static func norm(_ s: String) -> String {
        var t = s
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US"))
            .lowercased()
        for junk in ["…", "...", "&", "\u{00A0}"] {
            t = t.replacingOccurrences(of: junk, with: " ")
        }
        // Типографские кавычки и тире → обычные символы, иначе «Don’t Save» ≠ «don't save».
        for (junk, plain) in [("\u{2019}", "'"), ("\u{2018}", "'"), ("\u{02BC}", "'"),
                              ("\u{201C}", "\""), ("\u{201D}", "\""),
                              ("\u{2013}", "-"), ("\u{2014}", "-")] {
            t = t.replacingOccurrences(of: junk, with: plain)
        }
        t = t.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).joined(separator: " ")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func matches(_ text: String, patterns: [String]) -> Bool {
        let t = norm(text)
        guard !t.isEmpty else { return false }
        for pattern in patterns {
            let n = norm(pattern)
            guard !n.isEmpty else { continue }
            if t == n || t.contains(n) { return true }
        }
        return false
    }

    public static func exact(_ text: String, patterns: [String]) -> Bool {
        let t = norm(text)
        guard !t.isEmpty else { return false }
        return patterns.contains { norm($0) == t }
    }
}
