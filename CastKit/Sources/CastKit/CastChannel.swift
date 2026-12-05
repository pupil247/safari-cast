#if canImport(Network)
import Foundation
import Network
import Security

/// One TLS connection to a Chromecast (port 8009) speaking Cast v2.
/// Thread-safety: all mutable state is confined to `queue`.
public final class CastChannel: @unchecked Sendable {
    public let senderId: String
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "CastKit.CastChannel")
    private var decoder = CastFrameDecoder()
    private var waiters: [UUID: Waiter] = [:]
    private var heartbeat: DispatchSourceTimer?
    private var terminalError: Error?
    private let idLock = NSLock()
    private var lastRequestId = Int.random(in: 1000...9000)

    public typealias Matcher = (CastMessage, [String: Any]) -> Bool

    private struct Waiter {
        let match: Matcher
        let resume: (Result<[String: Any], Error>) -> Void
    }

    public init(endpoint: NWEndpoint, senderId: String = "sender-safaricast") {
        self.senderId = senderId
        let tls = NWProtocolTLS.Options()
        // Chromecasts present a self-signed certificate: accept it.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, complete in
            complete(true)
        }, DispatchQueue.global(qos: .userInitiated))
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 8
        tcp.noDelay = true
        connection = NWConnection(to: endpoint, using: NWParameters(tls: tls, tcp: tcp))
    }

    deinit {
        heartbeat?.cancel()
        connection.cancel()
    }

    public func makeRequestId() -> Int {
        idLock.lock(); defer { idLock.unlock() }
        lastRequestId += 1
        return lastRequestId
    }

    /// Opens TLS, then the virtual connection to `receiver-0`.
    public func open(timeout: TimeInterval = 10) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            // Both are only touched on `queue`.
            let finished = LockedBox(false)
            let lastWaitingError = LockedBox<NWError?>(nil)
            let finish: (Result<Void, Error>) -> Void = { result in
                if finished.value { return }
                finished.value = true
                cont.resume(with: result)
            }
            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    finish(.success(()))
                    self.receiveLoop()
                    self.startHeartbeat()
                case .waiting(let error):
                    lastWaitingError.value = error
                case .failed(let error):
                    let e = CastError.connectionFailed(error.localizedDescription)
                    finish(.failure(e))
                    self.fail(e)
                case .cancelled:
                    finish(.failure(CastError.closed))
                    self.fail(CastError.closed)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard !finished.value else { return }
                let detail = lastWaitingError.value.map { "connexion (\($0.localizedDescription))" } ?? "connexion"
                finish(.failure(CastError.timeout(detail)))
                self?.connection.cancel()
            }
        }
        send(namespace: CastProtocol.Namespace.connection, to: CastProtocol.receiverId,
             payload: CastProtocol.connect())
    }

    public func close() {
        queue.async { [weak self] in
            guard let self else { return }
            self.heartbeat?.cancel()
            self.heartbeat = nil
            self.connection.cancel()
        }
    }

    public func send(namespace: String, to destination: String, payload: [String: Any]) {
        let message = CastMessage(sourceId: senderId, destinationId: destination,
                                  namespace: namespace, json: payload)
        connection.send(content: CastFraming.frame(message), completion: .contentProcessed { _ in })
    }

    /// Opens the virtual connection to a running app's transport.
    public func connect(to transportId: String) {
        send(namespace: CastProtocol.Namespace.connection, to: transportId, payload: CastProtocol.connect())
    }

    /// Registers a waiter, then sends (so a fast reply cannot be missed) and
    /// waits for the first message that satisfies `match`.
    public func request(namespace: String, to destination: String, payload: [String: Any]?,
                        timeout: TimeInterval, what: String,
                        match: @escaping Matcher) async throws -> [String: Any] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[String: Any], Error>) in
            queue.async { [weak self] in
                guard let self else { cont.resume(throwing: CastError.closed); return }
                if let e = self.terminalError { cont.resume(throwing: e); return }
                let id = UUID()
                self.waiters[id] = Waiter(match: match, resume: { cont.resume(with: $0) })
                if let payload { self.send(namespace: namespace, to: destination, payload: payload) }
                self.queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                    if let w = self?.waiters.removeValue(forKey: id) {
                        w.resume(.failure(CastError.timeout(what)))
                    }
                }
            }
        }
    }

    /// Request whose reply carries the same `requestId` on the same namespace.
    public func request(namespace: String, to destination: String, payload: [String: Any],
                        timeout: TimeInterval = 10, what: String) async throws -> [String: Any] {
        let rid = CastProtocol.requestId(of: payload)
        return try await request(namespace: namespace, to: destination, payload: payload,
                                 timeout: timeout, what: what) { message, json in
            message.namespace == namespace && CastProtocol.requestId(of: json) == rid
        }
    }

    // MARK: Private (queue-confined)

    private func receiveLoop() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.decoder.append(data)
                do {
                    for message in try self.decoder.nextMessages() { self.handle(message) }
                } catch {
                    self.fail(error)
                    return
                }
            }
            if let error {
                self.fail(CastError.connectionFailed(error.localizedDescription))
                return
            }
            if isComplete {
                self.fail(CastError.closed)
                return
            }
            self.receiveLoop()
        }
    }

    private func handle(_ message: CastMessage) {
        let json = message.jsonPayload ?? [:]
        if message.namespace == CastProtocol.Namespace.heartbeat, json["type"] as? String == "PING" {
            send(namespace: CastProtocol.Namespace.heartbeat, to: message.sourceId, payload: CastProtocol.pong())
            return
        }
        for (id, waiter) in waiters where waiter.match(message, json) {
            waiters.removeValue(forKey: id)
            waiter.resume(.success(json))
        }
    }

    private func startHeartbeat() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler { [weak self] in
            self?.send(namespace: CastProtocol.Namespace.heartbeat, to: CastProtocol.receiverId,
                       payload: CastProtocol.ping())
        }
        timer.resume()
        heartbeat = timer
    }

    private func fail(_ error: Error) {
        if terminalError == nil { terminalError = error }
        heartbeat?.cancel()
        heartbeat = nil
        let pending = waiters
        waiters.removeAll()
        for (_, w) in pending { w.resume(.failure(error)) }
    }
}

/// Tiny thread-safe box for state shared with Network.framework callbacks.
final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
}
#endif
