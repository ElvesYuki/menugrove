import Foundation
import Network
import GroveCore

enum DiagnosticCheck: String, CaseIterable, Sendable {
    case http = "HTTP", https = "HTTPS", socket = "WebSocket"
    var target: String {
        switch self {
        case .http: "http://example.com/"
        case .https: "https://chatgpt.com/"
        case .socket: "wss://ws.postman-echo.com/raw"
        }
    }

    func measure(_ endpoint: Endpoint) async -> HTTPSMeasurement? {
        guard !Task.isCancelled else { return nil }
        if self == .https { return try? await ProxyService.diagnose(endpoint) }
        guard let probe = try? TransportProbe(endpoint, check: self) else { return nil }
        return await probe.run()
    }
}

// One connection per test. State is confined to queue; timeouts and cancellation converge on finish.
private final class TransportProbe: @unchecked Sendable {
    private let queue = DispatchQueue(label: "MenuGrove.diagnostic")
    private let connection: NWConnection
    private let socket: Bool
    private let start = ContinuousClock.now
    private var reply = Data()
    private var completion: CheckedContinuation<HTTPSMeasurement?, Never>?
    private var cancelled = false

    init(_ endpoint: Endpoint, check: DiagnosticCheck) throws {
        socket = check == .socket
        let parameters = socket ? NWParameters.tls : NWParameters.tcp
        let context = NWParameters.PrivacyContext(description: "MenuGrove diagnostics")
        context.proxyConfigurations = [try ProxyService.diagnosticProxy(endpoint)]
        parameters.setPrivacyContext(context)
        if socket {
            let ws = NWProtocolWebSocket.Options()
            ws.maximumMessageSize = 4096
            parameters.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
            guard let url = URL(string: check.target) else { throw URLError(.badURL) }
            connection = NWConnection(to: .url(url), using: parameters)
        } else {
            connection = NWConnection(host: "example.com", port: 80, using: parameters)
        }
    }

    func run() async -> HTTPSMeasurement? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    self.completion = continuation
                    if self.cancelled { self.finish(nil); return }
                    self.connection.stateUpdateHandler = { [weak self = self] state in
                        guard let self, self.completion != nil else { return }
                        switch state {
                        case .ready:
                            if self.socket { self.ping() } else { self.head() }
                        case .failed, .cancelled, .waiting: self.finish(nil)
                        default: break
                        }
                    }
                    self.queue.asyncAfter(deadline: .now() + 8) { [weak self = self] in self?.finish(nil) }
                    self.connection.start(queue: self.queue)
                }
            }
        } onCancel: {
            self.queue.async { self.cancelled = true; self.finish(nil) }
        }
    }

    private func finish(_ status: Int?) {
        guard let completion else { return }
        self.completion = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        completion.resume(returning: status.map { HTTPSMeasurement(status: $0, elapsed: start.duration(to: .now)) })
    }

    private func ping() {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .ping)
        metadata.setPongHandler(queue) { [weak self] error in self?.finish(error == nil ? 101 : nil) }
        let context = NWConnection.ContentContext(identifier: "ping", metadata: [metadata])
        connection.send(content: Data(), contentContext: context, isComplete: true,
                        completion: .contentProcessed { [weak self] error in if error != nil { self?.finish(nil) } })
    }

    private func head() {
        connection.send(content: Data("HEAD / HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n\r\n".utf8),
                        completion: .contentProcessed { [weak self] error in
            if error != nil { self?.finish(nil) } else { self?.receive() }
        })
    }

    private func receive() {
        guard completion != nil else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096 - reply.count) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data { self.reply.append(data) }
            if let end = self.reply.range(of: Data("\r\n".utf8)) {
                let fields = String(decoding: self.reply[..<end.lowerBound], as: UTF8.self).split(separator: " ")
                guard fields.count >= 2, ["HTTP/1.0", "HTTP/1.1"].contains(fields[0]),
                      let code = Int(fields[1]), (200...599).contains(code) else { self.finish(nil); return }
                self.finish(code)
            } else if done || error != nil || self.reply.count >= 4096 { self.finish(nil) }
            else { self.receive() }
        }
    }
}
