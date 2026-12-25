import Foundation

package enum CheckFrequency: Int, Codable, CaseIterable, Sendable {
    case manual = 0, minute = 1, five = 5, fifteen = 15
}

package enum HealthEventKind: String, Codable, CaseIterable, Sendable {
    case offline, online, path, sleep, wake, down, restored, interrupted, route, direct, node, failed, passed, slow
    package var title: String {
        switch self {
        case .offline: L("网络路径不可用")
        case .online: L("网络路径恢复")
        case .path: L("网络路径或代理设置变化")
        case .sleep: L("系统睡眠")
        case .wake: L("系统唤醒")
        case .down: L("全局代理不可用")
        case .restored: L("全局代理恢复")
        case .interrupted: L("中断观测结束")
        case .route: L("应用出口变化")
        case .direct: L("观察到切换为直连")
        case .node: L("观察到切换为代理节点")
        case .failed: L("代理 HTTPS 检测失败")
        case .passed: L("代理 HTTPS 检测恢复")
        case .slow: L("HTTPS 持续高延迟")
        }
    }
}

package struct HealthEvent: Codable, Identifiable, Equatable, Sendable {
    package let id: UUID
    package let date: Date
    package let kind: HealthEventKind
    package let app: String?
    package let seconds: Int?
}

package struct LatencyPoint: Codable, Identifiable, Equatable, Sendable {
    package let id: UUID
    package let date: Date
    package let milliseconds: Int?
    package let status: Int?
}

package struct NetworkJournal: Codable, Equatable, Sendable {
    package var frequency = CheckFrequency.manual
    package var alerts = false
    package var notifyRecovery = false
    package var notifySlow = false
    package var trackRoutes = false
    package private(set) var events: [HealthEvent] = []
    package private(set) var samples: [LatencyPoint] = []
    package init() {}

    package mutating func prune(at now: Date) {
        let start = now.addingTimeInterval(-7 * 86400)
        events.removeAll { $0.date < start || $0.date > now || (!trackRoutes && $0.app != nil) }
        samples.removeAll { sample in
            sample.date < start || sample.date > now ||
                sample.milliseconds.map { !(1...600_000).contains($0) } == true ||
                sample.status.map { !(100...599).contains($0) } == true ||
                (sample.status == nil) != (sample.milliseconds == nil)
        }
        if events.count > 5000 { events.removeFirst(events.count - 5000) }
        if samples.count > 11000 { samples.removeFirst(samples.count - 11000) }
    }

    package mutating func clear() {
        events.removeAll()
        samples.removeAll()
    }

    package mutating func retain(_ ids: Set<String>) {
        events.removeAll { event in event.app.map { !ids.contains($0) } ?? false }
    }

    package mutating func log(_ kind: HealthEventKind, at date: Date, app: String? = nil, seconds: Int? = nil) {
        guard app == nil || trackRoutes else { return }
        if kind == .path, let last = events.last, last.kind == kind, abs(date.timeIntervalSince(last.date)) < 3 { return }
        events.append(HealthEvent(id: UUID(), date: date, kind: kind, app: app, seconds: seconds))
        prune(at: date)
    }

    @discardableResult
    package mutating func sample(at now: Date, status: Int?, milliseconds: Int?) -> HealthEventKind? {
        let recent = samples.suffix(2).filter { (0...1900).contains(now.timeIntervalSince($0.date)) }
        let ms = status == nil ? nil : milliseconds
        samples.append(LatencyPoint(id: UUID(), date: now, milliseconds: ms, status: status))
        prune(at: now)
        let kind: HealthEventKind
        if ms == nil && (recent.isEmpty || recent.last?.milliseconds != nil) { kind = .failed }
        else if ms != nil && !recent.isEmpty && recent.last?.milliseconds == nil { kind = .passed }
        else if (ms ?? 0) >= 1500, (recent.last?.milliseconds ?? 0) >= 1500,
                recent.count < 2 || (recent.first?.milliseconds ?? 0) < 1500 { kind = .slow }
        else { return nil }
        log(kind, at: now)
        return kind
    }

    package func filtered(since start: Date, kind: HealthEventKind?, app: String?) -> [HealthEvent] {
        events.reversed().filter { $0.date >= start && (kind == nil || $0.kind == kind) && (app == nil || $0.app == app) }
    }

    package func stats(since start: Date, now: Date, ongoing: Date? = nil) -> HealthStats {
        let points = samples.filter { $0.date >= start && $0.date <= now }
        let values = points.compactMap(\.milliseconds)
        var duration = ongoing.map { max(0, now.timeIntervalSince(max(start, $0))) } ?? 0
        var count = 0
        for event in events where event.date >= start && event.date <= now {
            if event.kind == .down { count += 1 }
            if let seconds = event.seconds {
                duration += min(Double(max(seconds, 0)), event.date.timeIntervalSince(start))
            }
        }
        return HealthStats(points: points, mean: values.isEmpty ? nil : Int(values.reduce(0.0) { $0 + Double($1) } / Double(values.count)),
                           peak: values.max(), responses: values.count, outages: count,
                           seconds: Int(min(duration, max(0, now.timeIntervalSince(start)))))
    }
}

package struct HealthStats: Sendable {
    package let points: [LatencyPoint]
    package let mean: Int?
    package let peak: Int?
    package let responses: Int
    package let outages: Int
    package let seconds: Int
    package var percent: Double? { points.isEmpty ? nil : 100 * Double(responses) / Double(points.count) }
}

package struct OutageTracker: Sendable {
    package private(set) var start: Date?
    private var notified = false
    private var mutedUntil = Date.distantPast
    package init() {}

    package mutating func update(available: Bool, at now: Date, journal: inout NetworkJournal) -> HealthEventKind? {
        if available {
            guard let start else { return nil }
            journal.log(.restored, at: now, seconds: max(0, Int(now.timeIntervalSince(start))))
            self.start = nil
            defer { notified = false }
            return notified && journal.alerts && journal.notifyRecovery ? .restored : nil
        }
        if start == nil {
            start = now
            journal.log(.down, at: now)
        }
        guard let start, journal.alerts, !notified, now >= mutedUntil,
              now.timeIntervalSince(start) >= 15 else { return nil }
        notified = true
        mutedUntil = now.addingTimeInterval(300)
        return .down
    }

    package mutating func pause(at now: Date, journal: inout NetworkJournal) {
        if let start { journal.log(.interrupted, at: now, seconds: max(0, Int(now.timeIntervalSince(start)))) }
        self.start = nil
        notified = false
    }
}
