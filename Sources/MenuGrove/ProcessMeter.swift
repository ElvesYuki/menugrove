import Darwin
import Foundation
import GroveCore

enum NetworkCounters {
    // Read only PID and numeric totals. Process names can contain commas or dots.
    static func parse(_ csv: String, pids: Set<Int32>) -> [Int32: Traffic] {
        var lines = csv.split(whereSeparator: \.isNewline).makeIterator()
        guard let header = lines.next() else { return [:] }
        let columns = header.split(separator: ",", omittingEmptySubsequences: false)
        guard let down = columns.firstIndex(of: "bytes_in"), let up = columns.firstIndex(of: "bytes_out"),
              down > 0, up > 0 else { return [:] }
        var result = [Int32: Traffic]()
        while let line = lines.next() {
            let row = line.split(separator: ",", omittingEmptySubsequences: false)
            let offset = row.count - columns.count
            guard offset >= 0, let suffix = row[offset].split(separator: ".").last,
                  let pid = Int32(suffix), pids.contains(pid),
                  let received = UInt64(row[offset + down]), let sent = UInt64(row[offset + up]) else { continue }
            result[pid] = Traffic(received, sent)
        }
        return result
    }

    // macOS nettop rejects the entire request above 20 PID filters.
    static func read(_ pids: Set<Int32>, sample: (Set<Int32>) -> [Int32: Traffic] = readBatch) -> [Int32: Traffic] {
        let ids = pids.sorted()
        let limit = 20
        var totals = [Int32: Traffic]()
        for start in stride(from: 0, to: ids.count, by: limit) {
            let batch = Set(ids[start...].prefix(limit))
            totals.merge(sample(batch)) { _, new in new }
        }
        return totals
    }

    private static func readBatch(_ pids: Set<Int32>) -> [Int32: Traffic] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-n", "-x", "-L", "1", "-J", "bytes_in,bytes_out"] +
            pids.flatMap { ["-p", String($0)] }
        process.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return [:] }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
            if process.isRunning { process.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [:] }
        return parse(String(decoding: data, as: UTF8.self), pids: pids)
    }
}

enum ProcessMeter {
    private static let timeScale: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1e9
    }()

    static func sample(roots: [String: String]) -> [Int32: ProcessSample] {
        guard !roots.isEmpty else { return [:] }
        var samples = [Int32: ProcessSample]()
        ProcessConnections.forEachProcess { pid, path in
            guard let id = RouteOwners.owner(of: path, roots: roots) else { return }
            var info = rusage_info_v2()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard status == 0 else { return }
            samples[pid] = ProcessSample(owner: id, start: info.ri_proc_start_abstime,
                cpuSeconds: (Double(info.ri_user_time) + Double(info.ri_system_time)) * timeScale,
                footprint: info.ri_phys_footprint, bytes: nil)
        }
        for (pid, bytes) in NetworkCounters.read(Set(samples.keys)) { samples[pid]?.bytes = bytes }
        return samples
    }
}
