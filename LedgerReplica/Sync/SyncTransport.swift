import Foundation

protocol SyncTransport: AnyObject {
    var incoming: AsyncStream<SyncWireMessage> { get }
    func send(_ message: SyncWireMessage) async throws
    func close()
}

final class InMemorySyncPipe {
    let left: InMemorySyncTransport
    let right: InMemorySyncTransport

    init() {
        var leftContinuation: AsyncStream<SyncWireMessage>.Continuation!
        var rightContinuation: AsyncStream<SyncWireMessage>.Continuation!
        let leftStream = AsyncStream<SyncWireMessage> { leftContinuation = $0 }
        let rightStream = AsyncStream<SyncWireMessage> { rightContinuation = $0 }
        left = InMemorySyncTransport(incoming: leftStream, outgoing: rightContinuation)
        right = InMemorySyncTransport(incoming: rightStream, outgoing: leftContinuation)
    }
}

final class InMemorySyncTransport: SyncTransport {
    let incoming: AsyncStream<SyncWireMessage>
    private let outgoing: AsyncStream<SyncWireMessage>.Continuation
    private var isClosed = false

    init(incoming: AsyncStream<SyncWireMessage>, outgoing: AsyncStream<SyncWireMessage>.Continuation) {
        self.incoming = incoming
        self.outgoing = outgoing
    }

    func send(_ message: SyncWireMessage) async throws {
        guard !isClosed else { return }
        outgoing.yield(message)
    }

    func close() {
        isClosed = true
        outgoing.finish()
    }
}
