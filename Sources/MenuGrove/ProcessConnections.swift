import Darwin
import Foundation
import GroveCore

// Only inspect established TCP peers belonging to tracked application bundles.
// A peer match establishes the first hop, never the proxy's outbound decision.
struct ProcessConnections {
    let owners: RouteOwners
    private(set) var connected = Set<String>()
    private(set) var sources = [String: String]()

    init(roots: [String: String], endpoints: [String: Endpoint]) {
        var paths = [String]()
        var linked = Set<String>()
        var candidates = [String: Set<String>]()
        Self.forEachProcess { pid, path in
            paths.append(path)
            guard let id = RouteOwners.owner(of: path, roots: roots), let endpoint = endpoints[id] else { return }
            for source in Self.matches(pid, endpoint) {
                linked.insert(id)
                candidates[source, default: []].insert(id)
            }
        }
        connected = linked
        owners = RouteOwners(roots: roots, processes: paths)
        sources = candidates.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    static func forEachProcess(_ visit: (Int32, String) -> Void) {
        let count = max(0, Int(proc_listallpids(nil, 0)))
        var pids = [Int32](repeating: 0, count: count + 256)
        let length = Int32(pids.count * MemoryLayout<Int32>.stride)
        let found = proc_listallpids(&pids, length)
        var buffer = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(max(0, Int(found))) where pid > 0 {
            guard proc_pidpath(pid, &buffer, 4096) > 0 else { continue }
            let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            visit(pid, path)
        }
    }

    private static func matches(_ pid: Int32, _ endpoint: Endpoint) -> [String] {
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: .init(), count: min(Int(needed) / stride + 16, 32768))
        let capacity = Int32(fds.count * stride)
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, capacity)
        guard size > 0 else { return [] }
        var info = socket_fdinfo()
        let length = Int32(MemoryLayout<socket_fdinfo>.size)
        var result = [String]()
        for fd in fds.prefix(Int(size) / stride) where fd.proc_fdtype == PROX_FDTYPE_SOCKET {
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, length) == length,
                  info.psi.soi_kind == SOCKINFO_TCP else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            let ip = tcp.tcpsi_ini
            guard tcp.tcpsi_state == TSI_S_ESTABLISHED,
                  Int(UInt16(truncatingIfNeeded: ip.insi_fport).bigEndian) == endpoint.port else { continue }
            let family = info.psi.soi_family
            guard family == AF_INET || family == AF_INET6 else { continue }
            func address(_ value: in6_addr) -> String {
                var addr = value
                var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                return withUnsafeBytes(of: &addr) { bytes in
                    let ptr = bytes.baseAddress!.advanced(by: family == AF_INET ? 12 : 0)
                    guard let string = inet_ntop(family, ptr, &text, socklen_t(INET6_ADDRSTRLEN)) else { return "" }
                    return String(cString: string)
                }
            }
            let peer = address(ip.insi_faddr.ina_6)
            guard peer == endpoint.host || (endpoint.host == "localhost" && ["127.0.0.1", "::1"].contains(peer)) else { continue }
            let port = UInt16(truncatingIfNeeded: ip.insi_lport).bigEndian
            result.append("\(address(ip.insi_laddr.ina_6)):\(port)")
        }
        return result
    }
}
