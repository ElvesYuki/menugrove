import Foundation

package extension Traffic {
    static func + (lhs: Traffic, rhs: Traffic) -> Traffic {
        func sum(_ a: UInt64, _ b: UInt64) -> UInt64 {
            a > .max - b ? .max : a + b
        }
        return Traffic(sum(lhs.received, rhs.received), sum(lhs.sent, rhs.sent))
    }

    var total: UInt64 { received > .max - sent ? .max : received + sent }

    func perSecond(_ interval: Double) -> Traffic {
        guard interval > 0, interval.isFinite else { return Traffic() }
        func rate(_ n: UInt64) -> UInt64 {
            let value = Double(n) / interval
            return value >= Double(UInt64.max) ? .max : UInt64(value)
        }
        return Traffic(rate(received), rate(sent))
    }

    // Keep the usable direction if only one interface counter resets.
    static func delta<Key: Hashable>(from old: [Key: Traffic], to new: [Key: Traffic]) -> Traffic? {
        var result: Traffic?
        for (key, value) in new {
            guard let prior = old[key], value.received >= prior.received || value.sent >= prior.sent else { continue }
            let down = value.received >= prior.received ? value.received - prior.received : 0
            let up = value.sent >= prior.sent ? value.sent - prior.sent : 0
            result = (result ?? Traffic()) + Traffic(down, up)
        }
        return result
    }
}

package struct ProcessSample: Sendable {
    package let owner: String
    package let start: UInt64
    package let cpuSeconds: Double
    package let footprint: UInt64
    package var bytes: Traffic?

    package init(owner: String, start: UInt64, cpuSeconds: Double, footprint: UInt64, bytes: Traffic?) {
        self.owner = owner
        self.start = start
        self.cpuSeconds = cpuSeconds
        self.footprint = footprint
        self.bytes = bytes
    }
}

package struct AppReading: Sendable {
    package var cpu: Double?
    package var memory: UInt64 = 0
    package var delta: Traffic?
    package var speed: Traffic?

    package static func compare(_ previous: [Int32: ProcessSample], _ current: [Int32: ProcessSample],
                                seconds: Double) -> [String: AppReading] {
        var result = [String: AppReading]()
        for (pid, item) in current {
            var app = result[item.owner] ?? AppReading()
            app.memory += min(item.footprint, UInt64.max - app.memory)
            defer { result[item.owner] = app }
            guard seconds > 0, seconds < 30, let old = previous[pid],
                  old.start == item.start, old.owner == item.owner else { continue }
            if item.cpuSeconds >= old.cpuSeconds {
                app.cpu = (app.cpu ?? 0) + (item.cpuSeconds - old.cpuSeconds) * 100 / seconds
            }
            if let a = old.bytes, let b = item.bytes, b.received >= a.received, b.sent >= a.sent {
                app.delta = (app.delta ?? Traffic()) + Traffic(b.received - a.received, b.sent - a.sent)
                app.speed = app.delta?.perSecond(seconds)
            }
        }
        return result
    }
}

package struct DailyTotals: Codable, Equatable, Sendable {
    package struct Amount: Codable, Equatable, Sendable {
        package var down: UInt64
        package var up: UInt64
        package var traffic: Traffic { Traffic(down, up) }

        init(_ value: Traffic) {
            down = value.received
            up = value.sent
        }
    }
    package private(set) var day: Date
    package private(set) var system: Amount?
    package private(set) var apps = [String: Amount]()

    package init(day: Date) { self.day = day }

    package mutating func move(to newDay: Date) {
        if day != newDay { self = Self(day: newDay) }
    }

    package mutating func record(_ bytes: Traffic, app: String? = nil) {
        if let app {
            apps[app] = Amount((apps[app]?.traffic ?? Traffic()) + bytes)
        } else {
            system = Amount((system?.traffic ?? Traffic()) + bytes)
        }
    }

    package mutating func retain(_ ids: Set<String>) {
        apps = apps.filter { ids.contains($0.key) }
    }
}
