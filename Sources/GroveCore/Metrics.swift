import Foundation

public struct Traffic: Equatable, Sendable {
    public var received: UInt64
    public var sent: UInt64

    public init(_ received: UInt64 = 0, _ sent: UInt64 = 0) {
        self.received = received
        self.sent = sent
    }

    public static func rate(from old: [String: Traffic], to new: [String: Traffic], seconds: Double) -> Traffic {
        guard seconds > 0, seconds < 5 else { return Traffic() }
        return delta(from: old, to: new)?.perSecond(seconds) ?? Traffic()
    }

    public static func format(_ bytes: UInt64) -> String {
        format(bytes, locale: nil)
    }

    package static func displayRate(_ bytes: UInt64) -> String {
        format(bytes, locale: AppLanguage.locale)
    }

    static func format(_ bytes: UInt64, locale: Locale?) -> String {
        var value = Double(bytes)
        var unit = 0
        let units = ["B", "K", "M", "G", "T", "P", "E"]
        while value >= 999.5 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let number = String(format: unit > 0 && value < 9.95 ? "%.1f" : "%.0f", locale: locale, value)
        return number + units[unit] + "/s"
    }
}
