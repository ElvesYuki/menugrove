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
        var down: Double = 0, up: Double = 0
        for (name, counter) in new {
            guard let prior = old[name] else { continue }
            if counter.received >= prior.received { down += Double(counter.received - prior.received) }
            if counter.sent >= prior.sent { up += Double(counter.sent - prior.sent) }
        }
        func perSecond(_ bytes: Double) -> UInt64 {
            let rate = bytes / seconds
            return rate >= Double(UInt64.max) ? .max : UInt64(rate)
        }
        return Traffic(perSecond(down), perSecond(up))
    }

    public static func format(_ bytes: UInt64) -> String {
        var value = Double(bytes)
        var unit = 0
        let units = ["B", "K", "M", "G", "T", "P", "E"]
        while value >= 999.5 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let number = String(format: unit > 0 && value < 9.95 ? "%.1f" : "%.0f", value)
        return number + units[unit] + "/s"
    }
}
