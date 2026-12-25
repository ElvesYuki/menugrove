import AppKit
import GroveCore

private struct Snapshot {
    let date = Date()
    let time = ProcessInfo.processInfo.systemUptime
    let cpu: (busy: UInt32, idle: UInt32)?
    let memory: Int?
    let interfaces: [String: Traffic]

    init() {
        var ticks = host_cpu_load_info()
        var vm = vm_statistics64()
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: ticks) / 4)
        let status = withUnsafeMutablePointer(to: &ticks) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        let t = ticks.cpu_ticks
        cpu = status == KERN_SUCCESS ? (t.0 &+ t.1 &+ t.3, t.2) : nil
        count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / 4)
        let result = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let used = Int64(vm.internal_page_count) - Int64(vm.purgeable_count)
            + Int64(vm.wire_count) + Int64(vm.compressor_page_count)
        let fraction = Double(used) * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory)
        memory = result == KERN_SUCCESS ? min(100, max(0, Int((fraction * 100).rounded()))) : nil
        interfaces = Self.traffic()
    }

    // NET_RT_IFLIST2 provides 64-bit counters. Count hardware links, not VPN copies.
    private static func traffic() -> [String: Traffic] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        var data = Data(count: size)
        let status = data.withUnsafeMutableBytes { sysctl(&mib, 6, $0.baseAddress, &size, nil, 0) }
        guard status == 0 else { return [:] }
        return data.withUnsafeBytes { bytes in
            var links = [String: Traffic]()
            var offset = 0
            while offset + 4 <= size {
                let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, offset + length <= size else { break }
                defer { offset += length }
                guard bytes[offset + 3] == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size else { continue }
                let msg = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var buffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
                guard if_indextoname(UInt32(msg.ifm_index), &buffer) != nil else { continue }
                let name = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
                links[name] = Traffic(msg.ifm_data.ifi_ibytes, msg.ifm_data.ifi_obytes)
            }
            return links
        }
    }
}

private actor MeterSampler {
    private var previous: Snapshot?

    func sample() -> (Int?, Int?, Traffic?, Traffic?) {
        let now = Snapshot()
        defer { previous = now }
        guard let last = previous else { return (nil, now.memory, nil, nil) }
        var load: Int?
        if let a = last.cpu, let b = now.cpu {
            let busy = Double(b.busy &- a.busy)
            let total = busy + Double(b.idle &- a.idle)
            if total > 0 { load = Int((busy * 100 / total).rounded()) }
        }
        let elapsed = now.time - last.time
        guard elapsed > 0, elapsed < 5, now.date.timeIntervalSince(last.date) < 5,
              let delta = Traffic.delta(from: last.interfaces, to: now.interfaces) else {
            return (load, now.memory, nil, nil)
        }
        return (load, now.memory, delta.perSecond(elapsed), delta)
    }
}

@MainActor
final class SystemMeter: ObservableObject {
    @Published private(set) var image: NSImage
    private var sampling: Task<Void, Never>?

    init(launcher: Launcher) {
        image = Self.draw(cpu: nil, memory: nil, traffic: Traffic())
        sampling = Task { [weak self] in
            let sampler = MeterSampler()
            while !Task.isCancelled {
                let (cpu, memory, traffic, delta) = await sampler.sample()
                launcher.monitor.tick(cpu: cpu, memory: memory, speed: traffic, delta: delta, launcher: launcher)
                let next = Self.preview(launcher)
                if next.accessibilityDescription != self?.image.accessibilityDescription || next.size != self?.image.size {
                    self?.image = next
                }
                let interval = launcher.monitor.samplingInterval
                try? await Task.sleep(for: .seconds(interval), tolerance: .milliseconds(100 * interval))
            }
        }
    }

    deinit { sampling?.cancel() }

    static func preview(_ model: Launcher) -> NSImage {
        let state = model.monitor
        let proxy = model.offline ? L("离线") : model.reachable == nil ? L("检测中") :
            model.reachable == false ? L("不可用") : model.confirmed ? L("已确认") : L("可达")
        return draw(cpu: state.cpu, memory: state.memory, traffic: state.speed ?? Traffic(),
                    metrics: model.options.metrics, total: state.today.system?.traffic.total,
                    proxy: proxy, latency: model.measurement?.milliseconds)
    }

    static func draw(cpu: Int?, memory: Int?, traffic: Traffic, metrics: Set<MenuMetric> = PanelOptions().metrics,
                     total: UInt64? = nil, proxy: String = "—", latency: Int? = nil) -> NSImage {
        if metrics.isEmpty {
            let icon = NSImage(systemSymbolName: "square.grid.2x2.fill", accessibilityDescription: "MenuGrove")!
            icon.isTemplate = true
            return icon
        }
        let percent: (Int?) -> String = { $0.map { "\($0)%" } ?? "—" }
        var labels = [String]()
        var columns = [(width: CGFloat, lines: [(String, CGFloat, Bool, Bool)])]()
        let stats = [(MenuMetric.cpu, "CPU", cpu), (.memory, "MEM", memory)].filter { metrics.contains($0.0) }
        labels += stats.map { L($0.0.rawValue) + " " + percent($0.2) }
        if stats.count == 2 {
            columns.append((54, [("CPU", 0, true, false), (percent(cpu), 54, false, true),
                                 ("MEM", 0, true, false), (percent(memory), 54, false, true)]))
        } else if let stat = stats.first {
            columns.append((31, [(stat.1, 0, true, false), (percent(stat.2), 0, false, false)]))
        }
        if metrics.contains(.speed) {
            let down = Traffic.displayRate(traffic.received), up = Traffic.displayRate(traffic.sent)
            labels += [L("下载 ") + down, L("上传 ") + up]
            columns.append((46, [("↓", 0, false, false), (down, 11, false, false),
                                 ("↑", 0, false, false), (up, 11, false, false)]))
        }
        func add(_ metric: MenuMetric, _ title: String, _ value: String, _ width: CGFloat) {
            guard metrics.contains(metric) else { return }
            labels.append(L(metric.rawValue) + " " + value)
            columns.append((width, [(title, 0, true, false), (value, 0, false, false)]))
        }
        add(.today, L("今日"), total.map { String(Traffic.displayRate($0).dropLast(2)) } ?? "—", 36)
        add(.proxy, L("代理短标题"), proxy, 40)
        add(.latency, L("延迟短标题"), latency.map { $0 > 9999 ? ">9.9s" : "\($0)ms" } ?? "—", 42)
        let width = 10 + columns.reduce(CGFloat(0)) { $0 + $1.width } + CGFloat(columns.count - 1) * 9
        let layout = columns
        let result = NSImage(size: NSSize(width: width, height: 22), flipped: true) { _ in
            var x: CGFloat = 5
            for column in layout {
                for (index, line) in column.lines.enumerated() {
                    let (text, offset, label, right) = line
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: label ? NSFont.systemFont(ofSize: 9, weight: .bold)
                                     : NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                        .foregroundColor: NSColor.black.withAlphaComponent(label ? 0.85 : 1)
                    ]
                    let origin = x + offset - (right ? (text as NSString).size(withAttributes: attributes).width : 0)
                    let row = index / (column.lines.count / 2)
                    (text as NSString).draw(at: NSPoint(x: origin, y: CGFloat(row * 11) - (label ? 0 : 0.5)), withAttributes: attributes)
                }
                x += column.width + 9
            }
            return true
        }
        result.isTemplate = true
        result.accessibilityDescription = labels.joined(separator: "，")
        return result
    }
}
