import Foundation

/// Разбор размеров вида «1,2 ГБ», «345 MB», «Zero KB».
public enum SizeParser {

    private static let regex = try! NSRegularExpression(
        pattern: "([0-9]+(?:[.,][0-9]+)?)\\s*(bytes?|байт[а-я]*|k|kb|kib|кб|m|mb|mib|мб|g|gb|gib|гб|t|tb|tib|тб)",
        options: [.caseInsensitive]
    )

    private static let zeroWords = ["zero", "ноль", "0 байт", "0 bytes"]

    public static func bytes(from text: String) -> Int64? {
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var total: Int64?
        for m in matches {
            guard m.numberOfRanges == 3 else { continue }
            let numberPart = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: ".")
            let unit = ns.substring(with: m.range(at: 2)).lowercased()
            guard let value = Double(numberPart) else { continue }
            let multiplier: Double
            switch unit {
            case "t", "tb", "tib", "тб": multiplier = 1_099_511_627_776
            case "g", "gb", "gib", "гб": multiplier = 1_073_741_824
            case "m", "mb", "mib", "мб": multiplier = 1_048_576
            case "k", "kb", "kib", "кб": multiplier = 1_024
            default: multiplier = 1
            }
            let add = Int64((value * multiplier).rounded())
            total = (total ?? 0) + add
        }
        return total
    }

    /// Сумма всех размеров, встретившихся в наборе строк.
    public static func sum(in texts: [String]) -> Int64 {
        var total: Int64 = 0
        for t in texts {
            if let v = bytes(from: t) { total += v }
        }
        return total
    }

    public static func looksZero(_ text: String) -> Bool {
        let t = Matcher.norm(text)
        return zeroWords.contains { t.contains(Matcher.norm($0)) }
    }
}

public enum Fmt {
    public static func bytes(_ value: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useAll]
        f.includesUnit = true
        return f.string(fromByteCount: value)
    }

    public static func files(_ count: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = " "
        return f.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    public static func duration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s) с" }
        let m = s / 60, r = s % 60
        if m < 60 { return "\(m) мин \(r) с" }
        return "\(m / 60) ч \(m % 60) мин"
    }
}
