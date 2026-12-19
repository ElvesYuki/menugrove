import Foundation
import Network
import GroveCore

private final class CompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return false }
        finished = true
        return true
    }
}

// Complete exactly once, including when a listener never responds.
func checkPort(_ endpoint: Endpoint) async -> Bool {
    guard let value = UInt16(exactly: endpoint.port), value > 0,
          let number = NWEndpoint.Port(rawValue: value) else { return false }
    return await withCheckedContinuation { continuation in
        let connection = NWConnection(host: NWEndpoint.Host(endpoint.host), port: number, using: .tcp)
        let queue = DispatchQueue(label: "MenuGrove.probe")
        let gate = CompletionGate()
        @Sendable func finish(_ success: Bool) {
            guard gate.claim() else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            continuation.resume(returning: success)
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready: finish(true)
            case .waiting(let error) where error == .posix(.ECONNREFUSED): finish(false)
            case .failed, .cancelled: finish(false)
            default: break
            }
        }
        queue.asyncAfter(deadline: .now() + 1.2) { finish(false) }
        connection.start(queue: queue)
    }
}

// Bind only to IPv4 loopback. No payload from the proxy or another local client
// is read by the listener. Its single-use greeting is never sent in CONNECT.
private final class LoopbackCheck: @unchecked Sendable {
    // All mutable state is confined to queue.
    private let queue = DispatchQueue(label: "MenuGrove.loopback")
    private let connection: NWConnection
    private let greeting = Data(UUID().uuidString.utf8)
    private var listener: NWListener?
    private var continuation: CheckedContinuation<Bool, Never>?
    private var buffer = Data()

    init(port: NWEndpoint.Port) {
        connection = NWConnection(host: .ipv4(.loopback), port: port, using: .tcp)
    }

    func run(socks: Bool) async -> Bool {
        await withCheckedContinuation { result in
            queue.async {
                self.continuation = result
                self.queue.asyncAfter(deadline: .now() + 0.6) { self.finish(false) }
                if socks { self.send(Data([5, 1, 0])) }
                else { self.startListener() }
            }
        }
    }

    private func finish(_ success: Bool) {
        guard let result = continuation else { return }
        continuation = nil
        listener?.cancel()
        connection.cancel()
        result.resume(returning: success)
    }

    private func startListener() {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        params.requiredInterfaceType = .loopback
        guard let server = try? NWListener(using: params) else { finish(false); return }
        listener = server
        server.newConnectionLimit = 1
        server.newConnectionHandler = { [weak self] peer in
            guard let self, self.continuation != nil else { peer.cancel(); return }
            peer.start(queue: self.queue)
            peer.send(content: self.greeting, completion: .contentProcessed { _ in peer.cancel() })
            self.queue.asyncAfter(deadline: .now() + 0.6) { peer.cancel() }
        }
        server.stateUpdateHandler = { [weak self] state in
            guard let self, self.continuation != nil else { return }
            switch state {
            case .ready:
                guard let port = self.listener?.port else { self.finish(false); return }
                let target = "127.0.0.1:\(port.rawValue)"
                self.send(Data("CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n\r\n".utf8))
            case .failed: self.finish(false)
            default: break
            }
        }
        server.start(queue: queue)
    }

    private func send(_ request: Data) {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .waiting, .failed: self?.finish(false)
            default: break
            }
        }
        connection.start(queue: queue)
        connection.send(content: request, completion: .contentProcessed { [weak self] error in
            if error != nil { self?.finish(false) } else { self?.receive() }
        })
    }

    private func receive() {
        guard continuation != nil else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096 - buffer.count) { [weak self] data, _, done, error in
            guard let self, self.continuation != nil else { return }
            if let data { self.buffer.append(data) }
            if self.listener == nil, self.buffer.count >= 2 {
                self.finish(self.buffer == Data([5, 0]))
            } else if let end = self.buffer.range(of: Data("\r\n\r\n".utf8)),
                      self.buffer.count >= end.upperBound + self.greeting.count {
                self.finish(ProxyDiscovery.acceptsTunnel(self.buffer, greeting: self.greeting))
            } else if done || error != nil || self.buffer.count >= 4096 {
                self.finish(false)
            } else { self.receive() }
        }
    }
}

extension ProxyService {
    static func confirmed(_ endpoint: Endpoint) async -> Bool {
        guard !Task.isCancelled, endpoint.valid, endpoint.host == "127.0.0.1",
              let port = NWEndpoint.Port(rawValue: UInt16(endpoint.port)) else { return false }
        return await LoopbackCheck(port: port).run(socks: endpoint.kind == .socks5)
    }
}
