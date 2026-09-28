import CryptoKit
import Foundation
import SwiftData

@MainActor
@Observable
final class SyncEngine {
    private static let backfillCompletionKey = "icost.change-journal-backfill.v2"
    private(set) var statusText = "未连接"
    private(set) var pendingPIN: String?
    private(set) var discoveredPeers: [BonjourPeer] = []
    private(set) var isAutoSyncEnabled = false
    private(set) var isExclusiveDataMigrationActive = false

    private let container: ModelContainer
    private let deviceID: UUID
    private let deviceName: String
    private var transports: [SyncTransport] = []
    private var connectingEndpoints: Set<String> = []
    private var browser: BonjourSyncBrowser?
    private var listener: BonjourSyncListener?
    private var didRegisterHandler = false
    private var isBackfilling = false
    private var activeStoreMutationCount = 0
    private var foregroundInteractionSources: Set<String> = []

    init(
        container: ModelContainer,
        deviceID: UUID = LocalDeviceIdentity.id,
        deviceName: String = LocalDeviceIdentity.name
    ) {
        self.container = container
        self.deviceID = deviceID
        self.deviceName = deviceName
        registerLocalBroadcast()
    }

    convenience init(context: ModelContext, deviceID: UUID = LocalDeviceIdentity.id, deviceName: String = LocalDeviceIdentity.name) {
        self.init(container: context.container, deviceID: deviceID, deviceName: deviceName)
    }

    func startAutoSync() {
        isAutoSyncEnabled = true
        guard !isExclusiveDataMigrationActive else { return }
        startAdvertising()
        startBrowsing()
        statusText = "正在后台查找已配对设备"
        Task(priority: .utility) { await self.backfillOffMainThread() }
    }

    func setForegroundInteraction(_ source: String, active: Bool) {
        if active {
            foregroundInteractionSources.insert(source)
        } else {
            foregroundInteractionSources.remove(source)
        }
    }

    func enterBackground() {
        statusText = "已进入后台，回到前台后会继续同步"
    }

    func startAdvertising() {
        if listener == nil {
            let listener = BonjourSyncListener(deviceID: deviceID) { [weak self] transport in
                Task { @MainActor in
                    self?.attach(transport)
                }
            }
            self.listener = listener
            listener.start()
        }
        if pendingPIN == nil {
            statusText = isAutoSyncEnabled ? "已在局域网等待同步" : "可被发现"
        }
    }

    func beginPairing() {
        pendingPIN = String(format: "%06d", Int.random(in: 0...999_999))
        startAdvertising()
        statusText = "可被发现，配对码 \(pendingPIN ?? "")"
    }

    func stopAdvertising() {
        listener?.stop()
        listener = nil
        pendingPIN = nil
        if browser == nil {
            statusText = "未连接"
        }
    }

    func startBrowsing() {
        guard browser == nil else { return }
        let browser = BonjourSyncBrowser { [weak self] peers in
            Task { @MainActor in
                self?.discoveredPeers = peers.filter { $0.deviceID != self?.deviceID }
                self?.autoConnectIfPossible()
            }
        }
        self.browser = browser
        browser.start()
    }

    func stopBrowsing() {
        browser?.stop()
        browser = nil
        discoveredPeers = []
    }

    func connect(to peer: BonjourPeer, pin: String? = nil) {
        guard !isExclusiveDataMigrationActive else { return }
        let token = String(describing: peer.endpoint)
        guard connectingEndpoints.insert(token).inserted else { return }
        BonjourSyncConnector.connect(endpoint: peer.endpoint) { [weak self] transport in
            Task { @MainActor in
                self?.connectingEndpoints.remove(token)
                self?.attach(transport, outgoingPIN: pin)
            }
        }
    }

    func attach(_ transport: SyncTransport, outgoingPIN: String? = nil) {
        guard !isExclusiveDataMigrationActive else {
            transport.close()
            return
        }
        transports.append(transport)
        statusText = "已连接，正在后台同步"
        Task(priority: .utility) {
            await self.runSession(on: transport, outgoingPIN: outgoingPIN)
        }
    }

    func ingest(_ envelopes: [ChangeEnvelope]) async throws -> [SyncApplyResult] {
        guard !isExclusiveDataMigrationActive else {
            throw SyncEngineError.exclusiveDataMigrationInProgress
        }
        activeStoreMutationCount += 1
        defer { activeStoreMutationCount -= 1 }
        let deviceID = self.deviceID
        let container = self.container
        return try await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            var results: [SyncApplyResult] = []
            let chunkSize = 80
            var index = 0
            while index < envelopes.count {
                let end = min(index + chunkSize, envelopes.count)
                let chunk = Array(envelopes[index..<end])
                results.append(contentsOf: try SyncApplier.apply(all: chunk, in: context, deviceID: deviceID, persistEach: false))
                index = end
                await Task.yield()
            }
            return results
        }.value
    }

    func pairedPeers() throws -> [SyncPeer] {
        try ModelContext(container).fetch(FetchDescriptor<SyncPeer>(sortBy: [SortDescriptor(\SyncPeer.pairedAt, order: .reverse)]))
    }

    func pendingConflicts() throws -> [SyncConflict] {
        try ModelContext(container).fetch(FetchDescriptor<SyncConflict>(predicate: #Predicate { $0.resolutionRaw == "pending" }))
    }

    func resolve(_ conflict: SyncConflict, takeRemote: Bool) async throws {
        guard !isExclusiveDataMigrationActive else {
            throw SyncEngineError.exclusiveDataMigrationInProgress
        }
        activeStoreMutationCount += 1
        defer { activeStoreMutationCount -= 1 }
        let deviceID = self.deviceID
        let container = self.container
        let conflictID = conflict.id
        try await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<SyncConflict>(predicate: #Predicate { $0.id == conflictID })
            descriptor.fetchLimit = 1
            guard let live = try context.fetch(descriptor).first else { return }
            if takeRemote {
                let envelope = ChangeEnvelope(
                    eventID: live.remoteEventID,
                    deviceID: deviceID,
                    logicalClock: try ChangeJournal.clockState(in: context, deviceID: deviceID).lamport + 1,
                    createdAt: .now,
                    entityType: SyncEntityType(rawValue: live.entityTypeRaw) ?? .entry,
                    entityID: live.entityID,
                    op: .upsert,
                    payload: live.remotePayload
                )
                _ = try SyncApplier.apply(envelope, in: context, deviceID: deviceID)
            }
            live.resolutionRaw = takeRemote ? "takeRemote" : "keepLocal"
            try context.save()
        }.value
    }

    func beginExclusiveDataMigration() async {
        guard !isExclusiveDataMigrationActive else { return }
        isExclusiveDataMigrationActive = true
        stopBrowsing()
        stopAdvertising()
        for transport in transports {
            transport.close()
        }
        transports.removeAll()
        while isBackfilling || activeStoreMutationCount > 0 {
            try? await Task.sleep(for: .milliseconds(50))
        }
        statusText = "账本迁移期间同步已暂停"
    }

    func endExclusiveDataMigration() {
        guard isExclusiveDataMigrationActive else { return }
        isExclusiveDataMigrationActive = false
        guard isAutoSyncEnabled else {
            statusText = "未连接"
            return
        }
        startAdvertising()
        startBrowsing()
        statusText = "正在后台查找已配对设备"
        Task(priority: .utility) { await self.backfillOffMainThread() }
    }

    private func registerLocalBroadcast() {
        guard !didRegisterHandler else { return }
        didRegisterHandler = true
        ChangeJournal.localHandlers.append { [weak self] envelope in
            Task { @MainActor in
                self?.broadcast(envelope)
            }
        }
    }

    private func broadcast(_ envelope: ChangeEnvelope) {
        let transports = self.transports
        Task(priority: .utility) {
            for transport in transports {
                try? await transport.send(.events([envelope]))
            }
        }
        if !transports.isEmpty {
            statusText = "已在后台推送最新记账"
        }
    }

    private func autoConnectIfPossible() {
        let knownIDs = Set((try? pairedPeers().map(\.deviceID)) ?? [])
        for peer in discoveredPeers {
            if let remoteID = peer.deviceID {
                if remoteID == deviceID { continue }
                if !knownIDs.contains(remoteID) { continue }
                if deviceID.uuidString > remoteID.uuidString { continue }
            } else if knownIDs.isEmpty {
                continue
            }
            connect(to: peer)
        }
    }

    private func backfillOffMainThread() async {
        guard !isBackfilling, !isExclusiveDataMigrationActive else { return }
        isBackfilling = true
        defer { isBackfilling = false }
        let deviceID = self.deviceID
        let container = self.container
        let backfillCompletionKey = Self.backfillCompletionKey
        try? await Task.sleep(for: .milliseconds(500))
        PerformanceTrace.beginJournalBackfill()
        let insertedCount = await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let defaults = UserDefaults.standard
            let eventCount = (try? context.fetchCount(FetchDescriptor<ChangeEvent>())) ?? 0
            if defaults.bool(forKey: backfillCompletionKey), eventCount > 0 {
                return 0
            }
            do {
                let inserted = try await ChangeJournal.backfillMissing(
                    in: context,
                    deviceID: deviceID,
                    betweenBatches: { await self.waitUntilForegroundIdle() }
                )
                defaults.set(true, forKey: backfillCompletionKey)
                return inserted
            } catch {
                return 0
            }
        }.value
        PerformanceTrace.endJournalBackfill(total: insertedCount)

        if insertedCount > 0 {
            statusText = "已在后台补齐历史同步记录"
            for transport in transports {
                try? await sendPullAndEvents(on: transport)
            }
        }
    }

    private func waitUntilForegroundIdle() async {
        while !foregroundInteractionSources.isEmpty {
            try? await Task.sleep(for: .milliseconds(80))
        }
        await Task.yield()
    }

    private func runSession(on transport: SyncTransport, outgoingPIN: String?) async {
        do {
            try await transport.send(.hello(deviceID: deviceID, deviceName: deviceName))
            if let outgoingPIN {
                try await transport.send(.pairRequest(deviceID: deviceID, deviceName: deviceName, pin: outgoingPIN))
            }
            for await message in transport.incoming {
                switch message {
                case .hello(let remoteID, let name):
                    if let key = try sharedKey(for: remoteID) {
                        (transport as? NetworkSyncTransport)?.setSealingKey(key)
                        await updateStatus("已自动连上 \(name)，正在同步")
                        try await sendPullAndEvents(on: transport)
                    } else if pendingPIN == nil {
                        await updateStatus("发现未配对设备 \(name)")
                    }
                case .pairRequest(let remoteID, let name, let pin):
                    if pin == pendingPIN {
                        let key = PairingKey.transportKey(pin: pin)
                        (transport as? NetworkSyncTransport)?.setSealingKey(key)
                        try await rememberPeer(deviceID: remoteID, fallbackName: name, key: key)
                        try await transport.send(.pairAccepted(deviceID: deviceID, deviceName: deviceName))
                        pendingPIN = nil
                        await updateStatus("已配对 \(name)")
                        try await sendPullAndEvents(on: transport)
                    } else {
                        try await transport.send(.pairRejected)
                    }
                case .pairAccepted(let remoteID, let name):
                    let key = PairingKey.transportKey(pin: outgoingPIN ?? pendingPIN ?? "")
                    (transport as? NetworkSyncTransport)?.setSealingKey(key)
                    try await rememberPeer(deviceID: remoteID, fallbackName: name, key: key)
                    pendingPIN = nil
                    await updateStatus("已配对 \(name)")
                    try await sendPullAndEvents(on: transport)
                case .pairRejected:
                    await updateStatus("配对失败")
                case .pullSince(let clock):
                    let events = try await eventsAfter(clock)
                    try await transport.send(.events(events))
                case .events(let events):
                    _ = try await ingest(events)
                    let highest = try await highestClock()
                    try await transport.send(.ack(highestClock: highest))
                    await updateStatus("已同步")
                case .ack(let highest):
                    try await updatePeerClock(highest)
                }
            }
        } catch {
            await updateStatus("同步中断：\(error.localizedDescription)")
        }
        transports.removeAll { $0 === transport }
    }

    private func sendPullAndEvents(on transport: SyncTransport) async throws {
        let watermark = try await pairedWatermark()
        try await transport.send(.pullSince(clock: watermark))
        let events = try await eventsAfter(watermark)
        for start in stride(from: 0, to: events.count, by: 80) {
            let end = min(start + 80, events.count)
            try await transport.send(.events(Array(events[start..<end])))
            await Task.yield()
        }
    }

    private func eventsAfter(_ clock: UInt64) async throws -> [ChangeEnvelope] {
        let container = self.container
        return try await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            return try ChangeJournal.events(after: clock, in: context)
        }.value
    }

    private func highestClock() async throws -> UInt64 {
        let container = self.container
        return try await Task.detached(priority: .utility) {
            try ChangeJournal.highestClock(in: ModelContext(container))
        }.value
    }

    private func pairedWatermark() async throws -> UInt64 {
        let container = self.container
        return try await Task.detached(priority: .utility) {
            try ModelContext(container).fetch(FetchDescriptor<SyncPeer>()).map(\.lastSeenClock).min() ?? 0
        }.value
    }

    private func sharedKey(for remoteID: UUID) throws -> Data? {
        var descriptor = FetchDescriptor<SyncPeer>(predicate: #Predicate { $0.deviceID == remoteID })
        descriptor.fetchLimit = 1
        return try ModelContext(container).fetch(descriptor).first?.sharedKey
    }

    private func rememberPeer(deviceID remoteID: UUID, fallbackName: String, key: Data) async throws {
        let container = self.container
        try await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<SyncPeer>(predicate: #Predicate { $0.deviceID == remoteID })
            descriptor.fetchLimit = 1
            if let existing = try context.fetch(descriptor).first {
                existing.deviceName = fallbackName
                existing.sharedKey = key
            } else {
                context.insert(SyncPeer(deviceID: remoteID, deviceName: fallbackName, sharedKey: key))
            }
            try context.save()
        }.value
    }

    private func updatePeerClock(_ clock: UInt64) async throws {
        let container = self.container
        try await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            for peer in try context.fetch(FetchDescriptor<SyncPeer>()) {
                peer.lastSeenClock = max(peer.lastSeenClock, clock)
            }
            try context.save()
        }.value
    }

    private func updateStatus(_ text: String) async {
        statusText = text
    }
}

enum PairingKey {
    static func derive(pin: String, localID: UUID, remoteName: String) -> Data {
        let material = Data("\(pin).\(localID.uuidString).\(remoteName)".utf8)
        let hash = SHA256.hash(data: material)
        return Data(hash)
    }

    static func transportKey(pin: String) -> Data {
        Data(SHA256.hash(data: Data("ledgerreplica.psk.\(pin)".utf8)))
    }
}

enum SyncEngineError: LocalizedError {
    case exclusiveDataMigrationInProgress

    var errorDescription: String? {
        switch self {
        case .exclusiveDataMigrationInProgress:
            "账本迁移正在执行，同步写入已暂停。"
        }
    }
}
