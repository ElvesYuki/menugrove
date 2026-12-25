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
                self?.image = Self.draw(cpu: cpu, memory: memory, traffic: traffic ?? Traffic())
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
            }
        }
    }

    deinit { sampling?.cancel() }

    static func draw(cpu: Int?, memory: Int?, traffic: Traffic) -> NSImage {
        let size = NSSize(width: 119, height: 22)
        let leadingInset: CGFloat = 5
        let percent: (Int?) -> String = { $0.map { "\($0)%" } ?? "—" }
        let result = NSImage(size: size, flipped: true) { _ in
            func write(_ text: String, x: CGFloat, y: CGFloat, label: Bool = false, right: Bool = false) {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: label ? NSFont.systemFont(ofSize: 9, weight: .bold)
                                 : NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                    .foregroundColor: NSColor.black.withAlphaComponent(label ? 0.85 : 1)
                ]
                let value = text as NSString
                let origin = right ? x - value.size(withAttributes: attributes).width : x
                value.draw(at: NSPoint(x: leadingInset + origin, y: y), withAttributes: attributes)
            }
            for (index, value) in [cpu, memory].enumerated() {
                let y = CGFloat(index * 11)
                write(index == 0 ? "CPU" : "MEM", x: 0, y: y, label: true)
                write(percent(value), x: 54, y: y - 0.5, right: true)
                let speed = Traffic.format(index == 0 ? traffic.received : traffic.sent)
                // Keep both columns stationary as the number of digits changes.
                write(index == 0 ? "↓" : "↑", x: 63, y: y - 0.5)
                write(speed, x: 74, y: y - 0.5)
            }
            return true
        }
        result.isTemplate = true
        result.accessibilityDescription = "CPU \(percent(cpu))，内存 \(percent(memory))，下载 \(Traffic.format(traffic.received))，上传 \(Traffic.format(traffic.sent))"
        return result
    }
}
