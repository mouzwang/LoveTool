import CryptoKit
import Foundation
import Network

struct BonjourPeer: Identifiable, Hashable {
    var id: String { deviceID?.uuidString ?? name }
    var name: String
    var deviceID: UUID?
    var endpoint: NWEndpoint
}

enum BonjourSync {
    static let serviceType = "_ledgerreplica._tcp"
    static let networkQueue = DispatchQueue(label: "ledgerreplica.sync.network", qos: .utility)

    static func tcpParameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        return parameters
    }
}

final class BonjourSyncListener {
    private var listener: NWListener?
    private let onTransport: (SyncTransport) -> Void
    private let deviceID: UUID

    init(deviceID: UUID, onTransport: @escaping (SyncTransport) -> Void) {
        self.deviceID = deviceID
        self.onTransport = onTransport
    }

    func start() {
        do {
            let listener = try NWListener(using: BonjourSync.tcpParameters())
            var txt = NWTXTRecord()
            txt["id"] = deviceID.uuidString
            listener.service = NWListener.Service(
                name: "LR-\(deviceID.uuidString.prefix(8))",
                type: BonjourSync.serviceType,
                txtRecord: txt
            )
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: BonjourSync.networkQueue)
                self?.onTransport(NetworkSyncTransport(connection: connection))
            }
            listener.start(queue: BonjourSync.networkQueue)
            self.listener = listener
        } catch {
            return
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }
}

final class BonjourSyncBrowser {
    private var browser: NWBrowser?
    private let onPeers: ([BonjourPeer]) -> Void

    init(onPeers: @escaping ([BonjourPeer]) -> Void) {
        self.onPeers = onPeers
    }

    func start() {
        let browser = NWBrowser(for: .bonjour(type: BonjourSync.serviceType, domain: nil), using: BonjourSync.tcpParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let peers = results.compactMap { result -> BonjourPeer? in
                guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                var remoteID: UUID?
                if case .bonjour(let txt) = result.metadata {
                    remoteID = UUID(uuidString: txt["id"] ?? "")
                }
                return BonjourPeer(name: name, deviceID: remoteID, endpoint: result.endpoint)
            }
            self?.onPeers(peers)
        }
        browser.start(queue: BonjourSync.networkQueue)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

enum BonjourSyncConnector {
    static func connect(endpoint: NWEndpoint, onTransport: @escaping (SyncTransport) -> Void) {
        let connection = NWConnection(to: endpoint, using: BonjourSync.tcpParameters())
        connection.start(queue: BonjourSync.networkQueue)
        onTransport(NetworkSyncTransport(connection: connection))
    }
}

final class NetworkSyncTransport: SyncTransport {
    let incoming: AsyncStream<SyncWireMessage>
    private let continuation: AsyncStream<SyncWireMessage>.Continuation
    private let connection: NWConnection
    private var buffer = Data()
    private let lock = NSLock()
    private var sealingKey: Data?

    init(connection: NWConnection, sealingKey: Data? = nil) {
        self.connection = connection
        self.sealingKey = sealingKey
        var continuation: AsyncStream<SyncWireMessage>.Continuation!
        incoming = AsyncStream { continuation = $0 }
        self.continuation = continuation
        receive()
    }

    func setSealingKey(_ key: Data) {
        lock.lock()
        sealingKey = key
        lock.unlock()
    }

    func send(_ message: SyncWireMessage) async throws {
        let payload = try SyncJSON.encode(message)
        let key = currentKey()
        let body = try key.map { try Seal.box(payload, key: $0) } ?? payload
        var packet = Data()
        var length = UInt32(body.count).bigEndian
        packet.append(Data(bytes: &length, count: 4))
        packet.append(body)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: packet, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func close() {
        connection.cancel()
        continuation.finish()
    }

    private func currentKey() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return sealingKey
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data { self.buffer.append(data) }
            self.drain()
            if isComplete || error != nil {
                self.continuation.finish()
                return
            }
            self.receive()
        }
    }

    private func drain() {
        while buffer.count >= 4 {
            let length = Int(buffer.prefix(4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian })
            guard length >= 0, buffer.count >= 4 + length else { return }
            let body = buffer.subdata(in: 4..<(4 + length))
            buffer.removeSubrange(0..<(4 + length))
            let key = currentKey()
            let payload: Data
            if let key, let opened = try? Seal.open(body, key: key) {
                payload = opened
            } else {
                payload = body
            }
            if let message = try? SyncJSON.decode(SyncWireMessage.self, from: payload) {
                continuation.yield(message)
            }
        }
    }
}

enum Seal {
    static func box(_ data: Data, key: Data) throws -> Data {
        let symmetric = SymmetricKey(data: key)
        return try ChaChaPoly.seal(data, using: symmetric).combined
    }

    static func open(_ data: Data, key: Data) throws -> Data {
        let symmetric = SymmetricKey(data: key)
        let box = try ChaChaPoly.SealedBox(combined: data)
        return try ChaChaPoly.open(box, using: symmetric)
    }
}
