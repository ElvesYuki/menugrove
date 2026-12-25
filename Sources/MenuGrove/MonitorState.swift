import Foundation
import GroveCore
import Observation

struct SpeedPoint: Identifiable {
    let time: Date
    let speed: Traffic
    var id: Date { time }
}

extension Array where Element == SpeedPoint {
    // Don't draw a continuous line across a failed sample or a clock change.
    mutating func record(_ speed: Traffic?, at now: Date) {
        guard let speed else {
            if !isEmpty { removeAll() }
            return
        }
        if let last, now <= last.time { removeAll() }
        removeAll { now.timeIntervalSince($0.time) > 60 }
        append(SpeedPoint(time: now, speed: speed))
    }
}

@MainActor @Observable
final class MonitorState {
    private(set) var cpu: Int?
    private(set) var memory: Int?
    private(set) var speed: Traffic?
    private(set) var apps = [String: AppReading]()
    private(set) var history = [SpeedPoint]()
    private(set) var appHistory = [String: [SpeedPoint]]()
    private(set) var today: DailyTotals
    private(set) var saveFailed = false

    private let file: URL
    private var lastSave = Date.distantPast
    private var saved: DailyTotals?
    private var lastSample: Date?
    private var previous = [Int32: ProcessSample]()
    private var sampling = false
    @ObservationIgnored private var viewers = 0
    var samplingInterval: Int { viewers > 0 ? 1 : 2 }
    private var generation = UUID()

    init(directory: URL) {
        file = directory.appending(path: "traffic-today.json")
        let day = Calendar.current.startOfDay(for: Date())
        let stored = try? JSONDecoder().decode(DailyTotals.self, from: Data(contentsOf: file))
        saved = stored
        if let stored, stored.day == day { today = stored }
        else { today = DailyTotals(day: day) }
    }

    func visibility(_ visible: Bool) {
        viewers = max(0, viewers + (visible ? 1 : -1))
    }

    func retain(_ ids: Set<String>) {
        generation = UUID()
        previous = previous.filter { ids.contains($0.value.owner) }
        apps = apps.filter { ids.contains($0.key) }
        appHistory = appHistory.filter { ids.contains($0.key) }
        today.retain(ids)
        if saved != nil { flush() }
    }

    func processChanged(_ id: String) {
        generation = UUID()
        apps[id] = nil
        previous = previous.filter { $0.value.owner != id }
        appHistory[id] = nil
        lastSample = previous.isEmpty ? nil : lastSample
    }

    func flush() {
        lastSave = Date()
        guard saved != today else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(today).write(to: file, options: .atomic)
            saved = today
            saveFailed = false
        } catch { saveFailed = true }
    }

    func tick(cpu: Int?, memory: Int?, speed: Traffic?, delta: Traffic?, launcher: Launcher) {
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        if self.cpu != cpu { self.cpu = cpu }
        if self.memory != memory { self.memory = memory }
        if self.speed != speed { self.speed = speed }
        if day != today.day {
            today.move(to: day)
            previous = [:]
            apps = [:]
            history = []
            appHistory = [:]
            generation = UUID()
            flush()
        } else if let delta { today.record(delta) }
        history.record(speed, at: now)
        if abs(now.timeIntervalSince(lastSave)) >= 30 { flush() }

        guard !launcher.needsRecovery, !sampling,
              abs(now.timeIntervalSince(lastSample ?? .distantPast)) >= (viewers > 0 ? 1.8 : 9.5) else { return }
        let roots = Dictionary(uniqueKeysWithValues: launcher.prefs.apps.compactMap { entry -> (String, String)? in
            guard let path = entry.running?.bundleURL?.path else { return nil }
            return (entry.id, path)
        })
        if roots.isEmpty {
            if !previous.isEmpty { previous = [:] }
            if !apps.isEmpty { apps = [:] }
            if !appHistory.isEmpty { appHistory = [:] }
            lastSample = now
            return
        }
        sampling = true
        let id = generation
        Task {
            defer { sampling = false }
            let current = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: ProcessMeter.sample(roots: roots))
                }
            }
            guard id == generation, !launcher.needsRecovery, today.day == day else { return }
            let interval = now.timeIntervalSince(lastSample ?? now)
            apps = AppReading.compare(previous, current, seconds: interval)
            previous = current
            lastSample = now
            for (app, reading) in apps {
                if let delta = reading.delta { today.record(delta, app: app) }
                appHistory[app, default: []].record(reading.speed, at: now)
            }
            appHistory = appHistory.filter { apps[$0.key] != nil }
        }
    }
}
