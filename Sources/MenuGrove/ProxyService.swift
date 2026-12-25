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
        let data = try await controllerData(port: port, token: token, connections: false)
        return try JSONDecoder().decode(ListenerConfig.self, from: data)
    }

    static func controllerData(port: Int, token: String, connections: Bool) async throws -> Data {
        let path = connections ? "connections" : "configs"
        guard (1...65535).contains(port), let url = URL(string: "http://127.0.0.1:\(port)/\(path)") else {
            throw URLError(.badURL)
        }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 3
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let (bytes, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let limit = connections ? 4 * 1024 * 1024 : 1024 * 1024
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}

extension ProxyService {
    static func clients(running: Set<String>, directory: URL = .applicationSupportDirectory) async -> [(String, Endpoint)] {
        await ListenerFiles.shared.clients(running: running, directory: directory)
    }

    // Try only fixed loopback ports. A TCP accept alone is never a match.
    static func commonProxy() async -> Endpoint? {
        guard !Task.isCancelled else { return nil }
        return await withTaskGroup(of: Endpoint?.self) { group in
            for port in ProxyDiscovery.ports {
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    var endpoint = Endpoint()
                    endpoint.port = port
                    endpoint.kind = .socks5
                    guard await checkPort(endpoint) else { return nil }
                    if await confirmed(endpoint) { return endpoint }
                    endpoint.kind = .http
                    guard !Task.isCancelled, await confirmed(endpoint) else { return nil }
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

    static func diagnosticProxy(_ endpoint: Endpoint) throws -> ProxyConfiguration {
        guard endpoint.valid, let port = NWEndpoint.Port(rawValue: UInt16(endpoint.port)) else { throw URLError(.badURL) }
        let server = NWEndpoint.hostPort(host: NWEndpoint.Host(endpoint.host), port: port)
        var proxy = endpoint.kind == .http ? ProxyConfiguration(httpCONNECTProxy: server)
                                            : ProxyConfiguration(socksv5Proxy: server)
        proxy.allowFailover = false
        return proxy
    }

    // Manual or explicitly scheduled HEAD. Receiving a status is not proof of account access.
    static func diagnose(_ endpoint: Endpoint) async throws -> HTTPSMeasurement {
        guard let url = URL(string: "https://chatgpt.com/") else { throw URLError(.badURL) }
        let session = try diagnosticSession(endpoint)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        let start = ContinuousClock.now
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return HTTPSMeasurement(status: http.statusCode, elapsed: start.duration(to: .now))
    }

    static func diagnosticSession(_ endpoint: Endpoint) throws -> URLSession {
        let proxy = try diagnosticProxy(endpoint)
        let config = URLSessionConfiguration.ephemeral
        config.proxyConfigurations = [proxy]
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 8
        config.httpShouldSetCookies = false
        return URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
    }

    static func exitInfo(_ endpoint: Endpoint) async throws -> ExitInfo {
        let session = try diagnosticSession(endpoint)
        defer { session.invalidateAndCancel() }
        let url = URL(string: "https://ipwho.is/?fields=success,ip,country,region,connection.isp")!
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 16384 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try ExitInfo(data: data)
    }
}
