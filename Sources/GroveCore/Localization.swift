import Foundation

package enum AppLanguage: String, CaseIterable, Sendable {
    case system, simplified = "zh-Hans", traditional = "zh-Hant", english = "en", japanese = "ja"

    package static let preference = "MenuGrove.displayLanguage"
    // Resolve once at launch so menu bar, notifications and open windows agree.
    package static let selection = AppLanguage(rawValue: UserDefaults.standard.string(forKey: preference) ?? "") ?? .system
    package static let current = selection.resolved(Locale.preferredLanguages)
    package static let locale = selection == .system ? Locale.current : Locale(identifier: current.rawValue)

    package func resolved(_ preferences: [String]) -> AppLanguage {
        guard self == .system else { return self }
        for identifier in preferences {
            let language = Locale.Language(identifier: identifier)
            switch language.languageCode?.identifier {
            case "zh": return language.script?.identifier == "Hant" ? .traditional : .simplified
            case "ja": return .japanese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }

    package var name: String {
        switch self {
        case .system: L("跟随系统")
        case .simplified: "简体中文"
        case .traditional: "繁體中文"
        case .english: "English"
        case .japanese: "日本語"
        }
    }

    private static let bundle: Bundle? = Bundle.main.resourceURL.flatMap {
        Bundle(url: $0.appending(path: current.rawValue + ".lproj"))
    }

    static func text(_ key: String) -> String {
        let fallback: String = switch key {
        case "代理短标题": "代理"
        case "延迟短标题": "延迟"
        case "应用设置": "应用"
        default: key
        }
        return bundle?.localizedString(forKey: key, value: fallback, table: "Localizable") ?? fallback
    }

    // Substitute only in the template, never inside an app name, path or error message.
    package static func render(_ template: String, _ values: [String]) -> String {
        var remaining = template[...]
        var result = ""
        while let start = remaining.firstIndex(of: "{"), let end = remaining[start...].firstIndex(of: "}") {
            result += remaining[..<start]
            if let index = Int(remaining[remaining.index(after: start)..<end]), values.indices.contains(index) {
                result += values[index]
            } else { result += remaining[start...end] }
            remaining = remaining[remaining.index(after: end)...]
        }
        return result + remaining
    }
}

package func L(_ key: String, _ values: Any...) -> String {
    let template = AppLanguage.text(key)
    return values.isEmpty ? template : AppLanguage.render(template, values.map { String(describing: $0) })
}

package extension Date {
    func display(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: AppLanguage.locale))
    }
}
