import Network
import CFNetwork
import Foundation
import GroveCore

private final class LocalOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum ProxyService {
    static func system() -> Endpoint? {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return nil }
        return ProxySettings.systemEndpoint(settings)
    }

    static func controller(port: Int, token: String) async throws -> ListenerConfig {
        guard (1...65535).contains(port), let url = URL(string: "http://127.0.0.1:\(port)/configs") else {
            throw URLError(.badURL)
        }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForResource = 3
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let (bytes, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1024 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try JSONDecoder().decode(ListenerConfig.self, from: data)
    }
}

extension ProxyService {
    static func clients(running: Set<String>, directory: URL = .applicationSupportDirectory) async -> [(String, Endpoint)] {
        ProxyDiscovery.candidates(running: running) { path in
            let url = directory.appending(path: path)
            guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  info.isRegularFile == true, info.isSymbolicLink == false,
                  let size = info.fileSize, size <= 8 * 1024 * 1024,
                  let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            return try? file.read(upToCount: size)
        }
    }

    // Try only fixed loopback ports. A TCP accept alone is never a match.
    static func commonProxy() async -> Endpoint? {
        await withTaskGroup(of: Endpoint?.self) { group in
            for port in ProxyDiscovery.ports {
                group.addTask {
                    var endpoint = Endpoint()
                    endpoint.port = port
                    guard let socks = await handshake(port, socks: true) else { return nil }
                    if socks {
                        endpoint.kind = .socks5
                        return endpoint
                    }
                    guard await handshake(port, socks: false) == true else { return nil }
                    return endpoint
                }
            }
            var matches = [Int: Endpoint]()
            for await match in group {
                if let match { matches[match.port] = match }
            }
            return ProxyDiscovery.ports.lazy.compactMap { matches[$0] }.first
        }
    }

    // nil indicates a closed port, so there is no need for a second attempt.
    private static func handshake(_ port: Int, socks: Bool) async -> Bool? {
        guard let number = NWEndpoint.Port(rawValue: UInt16(port)) else { return false }
        let address = "127.0.0.1:\(port)"
        // A SOCKS greeting has no target. CONNECT names only this same loopback
        // listener; close the tunnel immediately without sending any payload.
        let request = socks ? Data([5, 1, 0])
            : Data("CONNECT \(address) HTTP/1.1\r\nHost: \(address)\r\n\r\n".utf8)
        return await withCheckedContinuation { continuation in
            let connection = NWConnection(host: .ipv4(.loopback), port: number, using: .tcp)
            let queue = DispatchQueue(label: "MenuGrove.loopback")
            let gate = CompletionGate()
            @Sendable func finish(_ success: Bool?) {
                guard gate.claim() else { return }
                connection.cancel()
                continuation.resume(returning: success)
            }
            @Sendable func receive(_ buffer: Data) {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 2048 - buffer.count) { data, _, done, error in
                    guard let data, !data.isEmpty else { finish(false); return }
                    let reply = buffer + data
                    if socks && reply.count >= 2 {
                        finish(reply == Data([5, 0]))
                    } else if reply.range(of: Data("\r\n\r\n".utf8)) != nil {
                        finish(ProxyDiscovery.acceptsTunnel(reply))
                    } else if done || error != nil || reply.count >= 2048 {
                        finish(false)
                    } else {
                        receive(reply)
                    }
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: request, completion: .contentProcessed { error in
                        if error != nil { finish(false) } else { receive(Data()) }
                    })
                case .waiting: finish(nil)
                case .failed: finish(false)
                default: break
                }
            }
            queue.asyncAfter(deadline: .now() + 0.35) { finish(false) }
            connection.start(queue: queue)
        }
    }
}
