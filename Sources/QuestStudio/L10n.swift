import Foundation

/// UI language. The Chinese text in the code IS the key; `English.table` maps it to English.
/// `tr("已保存 \(name)：\(info)")` builds the key "已保存 %@：%@", looks it up, then fills the values in —
/// so call sites stay readable and need no format strings. Switching is live (AppModel.uiLanguage →
/// `.id(lang)` on the root rebuilds every view); text already produced (status messages) stays as it was.
enum UILanguage: String, CaseIterable, Identifiable, Codable {
    case system, zh, en
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return tr("跟随系统")
        case .zh: return "简体中文"
        case .en: return "English"
        }
    }
}

enum L10n {
    static let key = "uiLanguage"
    /// resolved language actually used for lookups
    static var isEnglish: Bool = resolve()

    static func resolve() -> Bool {
        let pick = UILanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
        switch pick {
        case .zh: return false
        case .en: return true
        case .system:
            return !(Locale.preferredLanguages.first ?? "zh").lowercased().hasPrefix("zh")
        }
    }

    static func lookup(_ k: String) -> String {
        guard isEnglish else { return k }
        if let e = English.table[k] { return e }
        #if DEBUG
        missing.insert(k)
        #endif
        return k
    }
    #if DEBUG
    nonisolated(unsafe) static var missing = Set<String>()
    #endif
}

/// String literal with interpolations, recorded as literal parts + values (see `tr`).
struct TrString: ExpressibleByStringInterpolation {
    var key = ""
    var args: [String] = []

    init(stringLiteral value: String) { key = value }
    init(stringInterpolation: Interp) { key = stringInterpolation.key; args = stringInterpolation.args }

    struct Interp: StringInterpolationProtocol {
        var key = ""
        var args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { key += s.replacingOccurrences(of: "%", with: "%%") }
        mutating func appendInterpolation<T>(_ v: T) { key += "%@"; args.append(String(describing: v)) }
    }
}

/// Translate a UI string (Chinese source text → current language).
func tr(_ s: TrString) -> String {
    let raw = s.args.isEmpty ? s.key.replacingOccurrences(of: "%%", with: "%") : s.key
    var out = L10n.lookup(raw)
    guard !s.args.isEmpty else { return out }
    // positional "%1$@" first (lets a translation reorder), then plain "%@" in order
    for (i, a) in s.args.enumerated() { out = out.replacingOccurrences(of: "%\(i + 1)$@", with: a) }
    var res = "", idx = 0, rest = Substring(out)
    while let r = rest.range(of: "%@") {
        res += rest[..<r.lowerBound]
        res += idx < s.args.count ? s.args[idx] : ""
        idx += 1
        rest = rest[r.upperBound...]
    }
    return (res + rest).replacingOccurrences(of: "%%", with: "%")
}

/// Translate a runtime String (e.g. an enum raw value used as label).
func trv(_ s: String) -> String { L10n.lookup(s) }
