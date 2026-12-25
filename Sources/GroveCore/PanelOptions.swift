import Foundation

package enum MenuMetric: String, Codable, CaseIterable, Sendable {
    case cpu = "CPU", memory = "内存", speed = "网速", today = "今日流量", proxy = "代理状态", latency = "联网延迟"
}

package struct PanelShortcut: Codable, Equatable, Sendable {
    package enum Chord: String, Codable, CaseIterable, Sendable {
        case optionCommand = "⌥⌘", controlOption = "⌃⌥", controlCommand = "⌃⌘", shiftCommand = "⇧⌘", triple = "⌃⌥⌘"
    }
    package var chord = Chord.optionCommand
    package var letter = "G"
    package init() {}
}

package struct PanelOptions: Codable, Equatable, Sendable {
    package var enabled = false
    package var shortcut = PanelShortcut()
    package var detailed = true
    package var metrics: Set<MenuMetric> = [.cpu, .memory, .speed]
    package var pinned = Set<String>()
    package init() {}

    package func ordered(_ apps: [Entry]) -> [Entry] {
        apps.filter { pinned.contains($0.id) } + apps.filter { !pinned.contains($0.id) }
    }

    // Reorder only the visible slots in the same pin group. Hidden entries keep their positions.
    package func moving(_ source: String, onto target: String, in apps: [Entry], visible: Set<String>) -> [Entry]? {
        guard source != target else { return nil }
        let slots = apps.indices.filter {
            visible.contains(apps[$0].id) && pinned.contains(apps[$0].id) == pinned.contains(source)
        }
        var group = slots.map { apps[$0] }
        guard let from = group.firstIndex(where: { $0.id == source }),
              let to = group.firstIndex(where: { $0.id == target }) else { return nil }
        let item = group.remove(at: from)
        group.insert(item, at: to)
        var result = apps
        for (slot, entry) in zip(slots, group) { result[slot] = entry }
        return result
    }

    package static func step(_ current: String?, ids: [String], forward: Bool) -> String? {
        guard let current, let index = ids.firstIndex(of: current) else { return forward ? ids.first : ids.last }
        return ids[(index + (forward ? 1 : ids.count - 1)) % ids.count]
    }
}
