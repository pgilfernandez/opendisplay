#if os(macOS)
import Foundation
import Network

/// Separate discovery/control channel; video continues over _opensidecar._tcp.
@MainActor
final class ConnectionRequests: ObservableObject {
    static let serviceType = "_od-request._tcp"
    @Published private(set) var senders: [NWBrowser.Result] = []
    @Published private(set) var status = ""
    @Published private(set) var pending = false
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var generation = UUID()

    func advertise(handler: @escaping (String) -> String) {
        do {
            let listener = try NWListener(using: .tcp)
            listener.service = NWListener.Service(name: Host.current().localizedName ?? "Mac",
                                                  type: Self.serviceType)
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { connection.cancel(); return }
                let id = UUID()
                self.connections[id] = connection
                connection.start(queue: .main)
                self.readLine(connection, limit: 128) { [weak self] line in
                    guard let self, self.connections[id] != nil else { return }
                    let reply = line.flatMap { UUID(uuidString: $0) } == nil
                        ? "Invalid request" : handler(line!)
                    connection.send(content: Data((reply + "\n").utf8), completion: .contentProcessed { _ in
                        connection.cancel()
                        Task { @MainActor in self.connections.removeValue(forKey: id) }
                    })
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                    self?.connections.removeValue(forKey: id)?.cancel()
                }
            }
            listener.stateUpdateHandler = { state in
                if case .failed(let error) = state { Log.info("connection request listener: \(error)") }
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch { Log.info("connection request listener: \(error)") }
    }

    func browse() {
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.senders = results.sorted { Self.name($0) < Self.name($1) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state { self?.status = error.localizedDescription }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    static func name(_ result: NWBrowser.Result) -> String {
        if case .service(let name, _, _, _) = result.endpoint { return name }
        return "Mac"
    }

    func request(_ sender: NWBrowser.Result) {
        guard !pending else { return }
        pending = true
        status = "Waiting for approval on \(Self.name(sender))…"
        let token = UUID()
        generation = token
        let connection = NWConnection(to: sender.endpoint, using: .tcp)
        connections[token] = connection
        let finish: (String) -> Void = { [weak self] message in
            guard let self, self.generation == token, self.pending else { return }
            self.pending = false
            self.status = message
            if let connection = self.connections.removeValue(forKey: token) {
                connection.stateUpdateHandler = nil
                connection.cancel()
            }
        }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                connection.send(content: Data((StreamReceiver.installID + "\n").utf8),
                                completion: .contentProcessed { error in
                    if let error { finish(error.localizedDescription) }
                })
                self?.readLine(connection, limit: 512) { finish($0 ?? "Connection request failed") }
            case .failed(let error): finish(error.localizedDescription)
            default: break
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { finish("Connection request timed out. Try again.") }
    }

    private func readLine(_ connection: NWConnection, limit: Int, data: Data = Data(),
                          completion: @escaping (String?) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: limit - data.count) { [weak self] chunk, _, done, error in
            var buffer = data
            if let chunk { buffer.append(chunk) }
            if let end = buffer.firstIndex(of: 10) {
                completion(String(data: buffer[..<end], encoding: .utf8))
            } else if done || error != nil || buffer.count >= limit {
                completion(nil)
            } else {
                self?.readLine(connection, limit: limit, data: buffer, completion: completion)
            }
        }
    }

    func stop() {
        generation = UUID()
        browser?.cancel()
        browser = nil
        listener?.cancel()
        listener = nil
        connections.values.forEach {
            $0.stateUpdateHandler = nil
            $0.cancel()
        }
        connections.removeAll()
        senders = []
        pending = false
        status = ""
    }
}
#endif
