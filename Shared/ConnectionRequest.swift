#if os(macOS)
import Foundation
import Network

/// Separate discovery/control channel; video continues over _opensidecar._tcp.
@MainActor
final class ConnectionRequests: ObservableObject {
    static let serviceType = ConnectionRequestWire.serviceType
    @Published private(set) var senders: [NWBrowser.Result] = []
    @Published private(set) var status = ""
    @Published private(set) var pending = false
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var generation = UUID()

    func advertise(handler: @escaping (String) -> Bool) {
        guard listener == nil else { return }
        do {
            let listener = try NWListener(using: .tcp)
            listener.service = NWListener.Service(name: Host.current().localizedName ?? "Mac",
                                                  type: Self.serviceType)
            listener.newConnectionHandler = { [weak self] connection in
                guard let self, self.connections.count < 16 else { connection.cancel(); return }
                let id = UUID()
                self.connections[id] = connection
                connection.start(queue: .main)
                connection.receive(minimumIncompleteLength: ConnectionRequestWire.requestLength,
                                   maximumLength: ConnectionRequestWire.requestLength) {
                    [weak self] data, _, _, error in
                    MainThreadIsolation.run {
                        guard let self, self.connections[id] != nil else { return }
                        let installID = error == nil ? data.flatMap(ConnectionRequestWire.installID) : nil
                        let accepted = installID.map(handler) ?? false
                        connection.send(content: ConnectionRequestWire.reply(accepted: accepted),
                                        completion: .contentProcessed { [weak self] _ in
                            MainThreadIsolation.run {
                                self?.connections.removeValue(forKey: id)?.cancel()
                            }
                        })
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    self?.connections.removeValue(forKey: id)?.cancel()
                }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainThreadIsolation.run {
                    if case .failed(let error) = state {
                        Log.info("connection request listener: \(error)")
                        self?.listener?.cancel()
                        self?.listener = nil
                    }
                }
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch { Log.info("connection request listener: \(error)") }
    }

    func browse() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainThreadIsolation.run {
                self?.senders = results.sorted { Self.name($0) < Self.name($1) }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainThreadIsolation.run {
                if case .failed(let error) = state { self?.status = error.localizedDescription }
            }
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
        guard let requestData = ConnectionRequestWire.request(installID: StreamReceiver.installID) else {
            status = "Invalid receiver installation ID."
            return
        }
        pending = true
        status = "Requesting connection to \(Self.name(sender))…"
        let token = UUID()
        generation = token
        let connection = NWConnection(to: sender.endpoint, using: .tcp)
        connections[token] = connection
        let finish: @MainActor (String) -> Void = { [weak self] message in
            guard let self, self.generation == token, self.pending else { return }
            self.pending = false
            self.status = message
            if let connection = self.connections.removeValue(forKey: token) {
                connection.stateUpdateHandler = nil
                connection.cancel()
            }
        }
        connection.stateUpdateHandler = { state in
            MainThreadIsolation.run {
                switch state {
                case .ready:
                    connection.send(content: requestData, completion: .contentProcessed { error in
                        MainThreadIsolation.run {
                            if let error { finish(error.localizedDescription) }
                        }
                    })
                    connection.receive(minimumIncompleteLength: 2, maximumLength: 2) { data, _, _, error in
                        MainThreadIsolation.run {
                            if let error { finish(error.localizedDescription) }
                            else if data == ConnectionRequestWire.reply(accepted: true) {
                                finish("Request accepted — waiting for video…")
                            } else {
                                finish("Sender could not find this receiver. Wait a moment and try again.")
                            }
                        }
                    }
                case .failed(let error): finish(error.localizedDescription)
                default: break
                }
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { finish("Connection request timed out. Try again.") }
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
