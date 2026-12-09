import ImageIO
import SwiftData
import SwiftUI
import Observation
import PhotosUI
import UIKit

struct TransactionMetadata: Codable, Equatable {
    var isReimbursable = false
    var reimbursementNote = ""
    var discountMinor: Int64?
    var feeMinor: Int64?
    var tags: [String] = []
    var imagePaths: [String] = []
    var relatedEntryID: UUID?
    var relatedAmountMinor: Int64?

    var isEmpty: Bool {
        !isReimbursable
            && reimbursementNote.isEmpty
            && discountMinor == nil
            && feeMinor == nil
            && tags.isEmpty
            && imagePaths.isEmpty
            && relatedEntryID == nil
            && relatedAmountMinor == nil
    }
}

enum TransactionQuickAction: String, Identifiable {
    case reimbursement
    case discount
    case fee
    case images
    case tags

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reimbursement: "报销"
        case .discount: "优惠"
        case .fee: "手续费"
        case .images: "图片"
        case .tags: "选择标签"
        }
    }
}

enum TransactionMetadataStore {
    private static let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("LedgerMetadata", isDirectory: true)
    private static let recordsDirectoryName = "Records"
    private static let legacyMetadataFileName = "transactions.json"
    private static let tagsFileName = "tags.json"
    private static let lock = NSRecursiveLock()
    private static var records: [UUID: TransactionMetadata?] = [:]
    private static var legacyRecords: [String: TransactionMetadata]?
    private static var importedTagMap: [String: String]?
    static let refundIndexDidChange = Notification.Name("TransactionMetadataStore.refundIndexDidChange")
    private static var refundIndex: [UUID: Int64]?
    private static var refundMetadataByRecord: [UUID: TransactionMetadata] = [:]

    static func load(for entry: LedgerEntry) -> TransactionMetadata {
        if let pending = TransactionMetadataJournal.metadata(for: entry) { return pending }
        if let stored = load(for: entry.id) { return stored }
        return importedMetadata(for: entry, importedTags: localImportedTags())
    }

    static func load(for entry: LedgerEntry, importedTags: [String: String]) -> TransactionMetadata {
        if let pending = TransactionMetadataJournal.metadata(for: entry) { return pending }
        if let stored = load(for: entry.id) { return stored }
        return importedMetadata(for: entry, importedTags: importedTags)
    }

    static func load(for entryID: UUID) -> TransactionMetadata? {
        TransactionMetadataJournal.committedMetadata(for: entryID) ?? loadStored(for: entryID)
    }

    static func loadStored(for entryID: UUID) -> TransactionMetadata? {
        lock.withLock {
            if let cached = records[entryID] { return cached }
            let loaded: TransactionMetadata?
            if let url = try? metadataURL(for: entryID), FileManager.default.fileExists(atPath: url.path) {
                loaded = try? read(TransactionMetadata.self, from: url)
            } else {
                loaded = loadLegacyMetadata()[entryID.uuidString]
            }
            records[entryID] = .some(loaded)
            return loaded
        }
    }

    @discardableResult
    static func save(_ metadata: TransactionMetadata, for entryID: UUID) throws -> TransactionMetadata {
        try TransactionMetadataJournal.synchronized {
            let (previous, normalized) = try lock.withLock {
                let previous = loadStored(for: entryID)
                var normalized = metadata
                let stagedPaths = metadata.imagePaths.filter { $0.hasPrefix("Temporary/") }
                var copiedPaths: [String] = []
                do {
                    normalized.imagePaths = try normalized.imagePaths.map { path in
                        let persisted = try persistImage(at: path, for: entryID)
                        if path.hasPrefix("Temporary/") { copiedPaths.append(persisted) }
                        return persisted
                    }
                    try write(normalized, to: metadataURL(for: entryID))
                } catch {
                    copiedPaths.forEach(removeImage)
                    throw error
                }
                records[entryID] = .some(normalized)
                stagedPaths.forEach(removeImage)
                try? saveKnownTags(normalized.tags)

                let retained = Set(normalized.imagePaths)
                for path in previous?.imagePaths ?? [] where !retained.contains(path) {
                    removeImage(at: path)
                }
                return (previous, normalized)
            }
            updateRefundIndex(entryID: entryID, previous: previous, current: normalized)
            return normalized
        }
    }

    static func delete(for entryID: UUID) throws {
        try TransactionMetadataJournal.synchronized {
            let previous = try lock.withLock {
                let removed = loadStored(for: entryID)
                var legacy = loadLegacyMetadata()
                if legacy.removeValue(forKey: entryID.uuidString) != nil {
                    try write(legacy, to: baseDirectory().appendingPathComponent(legacyMetadataFileName))
                    legacyRecords = legacy
                }
                defer { records.removeValue(forKey: entryID) }
                let metadataURL = try metadataURL(for: entryID)
                if FileManager.default.fileExists(atPath: metadataURL.path) {
                    try FileManager.default.removeItem(at: metadataURL)
                }
                removed?.imagePaths.forEach(removeImage)
                let directory = try baseDirectory()
                    .appendingPathComponent("Attachments", isDirectory: true)
                    .appendingPathComponent(entryID.uuidString, isDirectory: true)
                try? FileManager.default.removeItem(at: directory)
                return removed
            }
            updateRefundIndex(entryID: entryID, previous: previous, current: nil)
        }
    }

    static func stageImage(_ data: Data) throws -> String {
        guard let image = UIImage(data: data),
              let normalizedData = image.jpegData(compressionQuality: 0.88) else {
            throw TransactionMetadataError.invalidImage
        }
        let relativePath = "Temporary/\(UUID().uuidString).jpg"
        let url = try url(for: relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try normalizedData.write(to: url, options: .atomic)
        return relativePath
    }

    static func imageURL(for relativePath: String) -> URL? {
        try? url(for: relativePath)
    }

    static func removeImage(at relativePath: String) {
        TransactionAttachmentThumbnailCache.remove(for: relativePath)
        guard let url = try? url(for: relativePath) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func availableTags() -> [String] {
        lock.withLock {
            let tags: [String] = (try? read([String].self, from: tagsURL())) ?? []
            return Array(Set(tags)).filter { !$0.isEmpty }.sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
        }
    }

    static func prepareRefundIndex(force: Bool = false) async {
        await Task.detached(priority: .utility) { ensureRefundIndexReady(force: force) }.value
    }

    static func ensureRefundIndexReady(force: Bool = false) {
        // A build and metadata writes share the journal's ordering. A writer can
        // wait for a build already in progress without publishing a stale index.
        TransactionMetadataJournal.synchronized {
            guard force || lock.withLock({ refundIndex == nil }) else { return }
            let pending = TransactionMetadataJournal.committedRecords()
            lock.withLock {
                var indexed: [UUID: TransactionMetadata] = [:]
                for (key, metadata) in loadLegacyMetadata() {
                    if let id = UUID(uuidString: key) { indexed[id] = metadata }
                }
                for url in recordFiles() {
                    guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
                    let metadata = try? read(TransactionMetadata.self, from: url)
                    records[id] = .some(metadata)
                    indexed[id] = metadata
                }
                for record in pending { indexed[record.entryID] = record.metadata }
                refundMetadataByRecord = indexed.filter { $0.value.relatedEntryID != nil }
                refundIndex = refundMetadataByRecord.values.reduce(into: [:]) { totals, metadata in
                    applyRefundMetadata(metadata, multiplier: 1, to: &totals)
                }
            }
            postRefundIndexDidChange()
        }
    }

    #if DEBUG
    static func resetRefundIndexForTesting() {
        lock.withLock {
            refundIndex = nil
            refundMetadataByRecord = [:]
        }
    }
    #endif

    static func resetCachesForTesting() {
        lock.withLock {
            records = [:]
            legacyRecords = nil
            importedTagMap = nil
            refundIndex = nil
            refundMetadataByRecord = [:]
        }
    }

    static func invalidateStoredRecord(_ id: UUID) {
        lock.withLock { _ = records.removeValue(forKey: id) }
    }

    static func refundedMinor(for entryID: UUID) -> Int64 {
        lock.withLock { refundIndex?[entryID] ?? 0 }
    }

    static func updateRefundIndex(entryID: UUID, previous: TransactionMetadata?, current: TransactionMetadata?) {
        guard previous?.relatedEntryID != nil || current?.relatedEntryID != nil else { return }
        let appliedInMemory = lock.withLock {
            guard refundIndex != nil else { return false }
            let applied = refundMetadataByRecord.removeValue(forKey: entryID)
            if let current, current.relatedEntryID != nil { refundMetadataByRecord[entryID] = current }
            if let applied { applyRefundMetadata(applied, multiplier: -1, to: &refundIndex!) }
            if let current { applyRefundMetadata(current, multiplier: 1, to: &refundIndex!) }
            return true
        }
        if appliedInMemory {
            postRefundIndexDidChange()
        } else {
            ensureRefundIndexReady()
        }
    }

    private static func applyRefundMetadata(
        _ metadata: TransactionMetadata,
        multiplier: Int64,
        to index: inout [UUID: Int64]
    ) {
        guard let relatedID = metadata.relatedEntryID else { return }
        let amount = max(0, metadata.relatedAmountMinor ?? 0)
        let updated = max(0, index[relatedID, default: 0] + multiplier * amount)
        index[relatedID] = updated == 0 ? nil : updated
    }

    private static func postRefundIndexDidChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: refundIndexDidChange, object: nil)
        }
    }

    static func storedEntryIDs() -> Set<UUID> {
        lock.withLock {
            let diskIDs = recordFiles().compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }
            let legacyIDs = loadLegacyMetadata().keys.compactMap { UUID(uuidString: $0) }
            return Set(diskIDs).union(legacyIDs)
        }
    }

    private static func recordFiles() -> [URL] {
        guard let directory = try? baseDirectory().appendingPathComponent(recordsDirectoryName, isDirectory: true) else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension.lowercased() == "json" }
    }

    private static func loadLegacyMetadata() -> [String: TransactionMetadata] {
        if let legacyRecords { return legacyRecords }
        let url = try? baseDirectory().appendingPathComponent(legacyMetadataFileName)
        let loaded = url.flatMap { try? read([String: TransactionMetadata].self, from: $0) } ?? [:]
        legacyRecords = loaded
        return loaded
    }

    private static func localImportedTags() -> [String: String] {
        lock.withLock {
            if let importedTagMap { return importedTagMap }
            let url = try? baseDirectory().appendingPathComponent("imported-tag-map.json")
            let loaded = url.flatMap { try? read([String: String].self, from: $0) } ?? [:]
            importedTagMap = loaded
            return loaded
        }
    }

    private static func saveKnownTags(_ tags: [String]) throws {
        guard !tags.isEmpty else { return }
        let merged = Array(Set(availableTags()).union(tags)).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        try write(merged, to: tagsURL())
    }

    private static func importedMetadata(for entry: LedgerEntry, importedTags: [String: String]) -> TransactionMetadata {
        var metadata = TransactionMetadata()
        guard !importedTags.isEmpty, let data = entry.tagSourceIdentifiersJSON.data(using: .utf8),
              let identifiers = try? JSONDecoder().decode([String].self, from: data),
              !identifiers.isEmpty else { return metadata }
        metadata.tags = identifiers.compactMap { importedTags[$0] }
        return metadata
    }

    static func persistImage(at relativePath: String, for entryID: UUID) throws -> String {
        guard relativePath.hasPrefix("Temporary/") else { return relativePath }
        let source = try url(for: relativePath)
        let finalPath = "Attachments/\(entryID.uuidString)/\(source.lastPathComponent)"
        let destination = try url(for: finalPath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return finalPath
    }

    private static func metadataURL(for entryID: UUID) throws -> URL {
        try baseDirectory()
            .appendingPathComponent(recordsDirectoryName, isDirectory: true)
            .appendingPathComponent("\(entryID.uuidString).json")
    }
    private static func tagsURL() throws -> URL { try baseDirectory().appendingPathComponent(tagsFileName) }

    private static func url(for relativePath: String) throws -> URL {
        try baseDirectory().appendingPathComponent(relativePath)
    }

    private static func baseDirectory() throws -> URL {
        guard let baseURL else { throw TransactionMetadataError.missingApplicationSupport }
        return baseURL
    }

    private static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}

enum TransactionMetadataError: LocalizedError {
    case invalidImage
    case missingApplicationSupport

    var errorDescription: String? {
        switch self {
        case .invalidImage: "无法读取所选图片"
        case .missingApplicationSupport: "无法访问应用数据目录"
        }
    }
}

struct TransactionEditorView: View {
    let entry: LedgerEntry?
    let preferredAccountID: UUID?
    let template: LedgerEntry?
    let onDismiss: (() -> Void)?

    init(
        entry: LedgerEntry? = nil,
        preferredAccountID: UUID? = nil,
        template: LedgerEntry? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.entry = entry
        self.preferredAccountID = preferredAccountID
        self.template = template
        self.onDismiss = onDismiss
    }

    var body: some View {
        ZStack {
            AppTheme.canvas.ignoresSafeArea()
            TransactionEditorContent(
                entry: entry,
                preferredAccountID: preferredAccountID,
                template: template,
                onDismiss: onDismiss
            )
        }
        .ignoresSafeArea(.keyboard)
    }
}

@Observable
private final class TransactionNoteDraft {
    var text: String

    init(text: String = "") {
        self.text = text
    }
}

struct TransactionEditorContent: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(TransactionCatalog.self) private var catalog

    let entry: LedgerEntry?
    let preferredAccountID: UUID?
    let template: LedgerEntry?
    let onDismiss: (() -> Void)?

    @State private var kind: EntryKind
    @State private var amountInput: TransactionAmountInput
    @State private var categoryName: String
    @State private var categorySourceIdentifier: String?
    @State private var accountID: UUID?
    @State private var destinationAccountID: UUID?
    @State private var occurredAt: Date
    @State private var noteDraft: TransactionNoteDraft
    @State private var validationMessage: String?
    @State private var presentedPicker: TransactionPicker?
    @State private var showsDatePicker = false
    @State private var isSaving = false
    @State private var showsCategorySettings = false
    @State private var categoryParent: TransactionCategorySnapshot?
    @State private var quickAction: TransactionQuickAction?
    @State private var metadata: TransactionMetadata
    @State private var keyboardHeight: CGFloat = 0
    @FocusState private var isNoteFocused: Bool

    init(
        entry: LedgerEntry? = nil,
        preferredAccountID: UUID? = nil,
        template: LedgerEntry? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.entry = entry
        self.preferredAccountID = preferredAccountID
        self.template = template
        self.onDismiss = onDismiss
        let seed = entry ?? template
        let sourceAccountID: UUID?
        let destinationAccountID: UUID?
        if let seed {
            let postings = seed.postings
            let sourcePosting: Posting? = postings.first(where: { $0.amountMinor < 0 })
                ?? postings.first
            let destinationPosting: Posting? = postings.first(where: { $0.amountMinor > 0 })
                ?? (postings.count >= 2 ? postings[1] : nil)
            sourceAccountID = sourcePosting?.account?.id
            destinationAccountID = seed.kind == .transfer ? destinationPosting?.account?.id : nil
        } else {
            sourceAccountID = preferredAccountID
            destinationAccountID = nil
        }
        _kind = State(initialValue: seed?.kind ?? .expense)
        _amountInput = State(initialValue: TransactionAmountInput(
            amount: seed.map { MoneyValue.decimalString($0.originalAmountMinor ?? $0.amountMinor) } ?? "",
            isInitialEdit: entry != nil
        ))
        _categoryName = State(initialValue: seed?.categoryName ?? "餐饮")
        _categorySourceIdentifier = State(initialValue: seed?.categorySourceIdentifier)
        _accountID = State(initialValue: sourceAccountID)
        _destinationAccountID = State(initialValue: destinationAccountID)
        _occurredAt = State(initialValue: seed?.occurredAt ?? .now)
        _noteDraft = State(initialValue: TransactionNoteDraft(text: seed?.note ?? ""))
        var initialMetadata = seed.map(TransactionMetadataStore.load(for:)) ?? TransactionMetadata()
        if initialMetadata.discountMinor == nil {
            initialMetadata.discountMinor = seed?.discountMinor
        }
        if entry == nil, template != nil {
            initialMetadata.relatedEntryID = nil
            initialMetadata.relatedAmountMinor = nil
            initialMetadata.imagePaths = []
        }
        _metadata = State(initialValue: initialMetadata)
    }

    private var selectableAccounts: [TransactionAccountSnapshot] {
        let ledgerID = selectedLedgerID
        return catalog.selectableAccounts(including: [accountID]).filter {
            $0.ledgerID == ledgerID || $0.id == accountID
        }
    }

    private var destinationAccounts: [TransactionAccountSnapshot] {
        catalog.selectableAccounts(including: [destinationAccountID])
    }

    private var selectedLedgerID: UUID? {
        catalog.accounts.first(where: { $0.id == accountID })?.ledgerID
            ?? entry?.ledger?.id
            ?? ActiveLedgerManager.shared.activeLedgerID
            ?? catalog.ledgers.first?.id
    }

    private var visibleCategories: [TransactionCategorySnapshot] {
        catalog.roots(kind: kind, ledgerID: selectedLedgerID)
    }

    private var selectedCategory: TransactionCategorySnapshot? {
        catalog.matchingCategory(
            kind: kind,
            ledgerID: selectedLedgerID,
            sourceIdentifier: categorySourceIdentifier,
            name: categoryName
        )
    }

    private func isSelected(_ root: TransactionCategorySnapshot, matching selectedCategory: TransactionCategorySnapshot?) -> Bool {
        guard let selectedCategory else { return false }
        if selectedCategory.id == root.id { return true }
        guard let selectedParentID = selectedCategory.parentSourceIdentifier,
              let rootID = root.sourceIdentifier else { return false }
        return selectedParentID == rootID
    }

    private var selectedAccount: TransactionAccountSnapshot? {
        selectableAccounts.first(where: { $0.id == accountID })
    }

    private var selectedDestinationAccount: TransactionAccountSnapshot? {
        destinationAccounts.first(where: { $0.id == destinationAccountID })
    }

    private func closeEditor() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    private var accent: Color {
        switch kind {
        case .income: AppTheme.income
        case .transfer: AppTheme.transfer
        default: AppTheme.expense
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                editorHeader

                Group {
                    if kind == .transfer {
                        transferAccounts
                    } else {
                        categoryGrid
                    }
                }
                .frame(maxHeight: .infinity)

                quickActions
                TransactionAmountPanel(
                    input: amountInput,
                    accent: accent,
                    occurredAt: $occurredAt,
                    noteDraft: noteDraft,
                    isNoteFocused: $isNoteFocused,
                    sitsAboveKeyboard: keyboardHeight >= 40,
                    onChooseDate: {
                        isNoteFocused = false
                        withAnimation(.easeOut(duration: 0.16)) {
                            showsDatePicker = true
                        }
                    }
                )
                if keyboardHeight < 40 {
                    TransactionNumberKeyboard(
                        input: amountInput,
                        accent: accent,
                        isSaving: isSaving,
                        onComplete: { save() }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .background(AppTheme.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                applyDefaults()
                if entry == nil, template == nil, onDismiss != nil {
                    PerformanceTrace.endComposerOpen()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification), perform: updateKeyboardHeight)
            .onDisappear {
                metadata.imagePaths.filter { $0.hasPrefix("Temporary/") }.forEach(TransactionMetadataStore.removeImage)
            }
            .onChange(of: kind) { _, newValue in
                amountInput.clearOperation()
                isNoteFocused = false
                if newValue != .transfer {
                    if let category = catalog.roots(kind: newValue, ledgerID: selectedLedgerID).first {
                        chooseCategory(category)
                    } else {
                        categoryName = newValue == .income ? "工资" : "餐饮"
                        categorySourceIdentifier = nil
                    }
                }
            }
            .onChange(of: quickAction) { _, _ in isNoteFocused = false }
            .onChange(of: presentedPicker) { _, _ in isNoteFocused = false }
            .onChange(of: showsCategorySettings) { _, shown in if shown { isNoteFocused = false } }
            .sheet(item: $presentedPicker) { picker in
                switch picker {
                case .sourceAccount:
                    AccountPickerSheet(
                        title: kind == .transfer ? "选择转出账户" : "选择账户",
                        accounts: selectableAccounts,
                        selectedID: accountID
                    ) { accountID = $0 }
                case .destinationAccount:
                    AccountPickerSheet(
                        title: "选择转入账户",
                        accounts: destinationAccounts.filter { $0.id != accountID },
                        selectedID: destinationAccountID
                    ) { destinationAccountID = $0 }
                }
            }
            .sheet(isPresented: $showsCategorySettings) {
                CategorySettingsView(kind: kind, ledgerID: selectedLedgerID)
                    .onDisappear { catalog.refresh(from: modelContext) }
            }
            .sheet(item: $categoryParent) { parent in
                CategoryChildrenSheet(parent: parent, children: catalog.children(of: parent)) { child in
                    chooseCategory(child)
                }
            }
            .sheet(item: $quickAction) { action in
                TransactionQuickActionSheet(action: action, metadata: $metadata)
            }
            .alert("无法保存", isPresented: Binding(
                get: { validationMessage != nil },
                set: { if !$0 { validationMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(validationMessage ?? "")
            }
        }
        .background(AppTheme.canvas)
        .ignoresSafeArea(.keyboard)
        .ignoresSafeArea(.container, edges: .bottom)
        .padding(.bottom, keyboardHeight)
        .overlay {
            if showsDatePicker {
                TransactionDatePickerCard(date: $occurredAt) {
                    withAnimation(.easeIn(duration: 0.14)) {
                        showsDatePicker = false
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private var editorHeader: some View {
        HStack {
            Button("取消") { closeEditor() }
                .foregroundStyle(.secondary)
            Spacer()
            Picker("类型", selection: $kind) {
                ForEach([EntryKind.expense, .income, .transfer]) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 148)
            Spacer()
            Text(catalog.ledgers.first(where: { $0.id == selectedLedgerID })?.name ?? "默认账本")
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.blue)
                .lineLimit(1)
                .frame(maxWidth: 90, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var categoryGrid: some View {
        let ledgerID = selectedLedgerID
        let categories = catalog.roots(kind: kind, ledgerID: ledgerID)
        let currentSelectedCategory = catalog.matchingCategory(
            kind: kind,
            ledgerID: ledgerID,
            sourceIdentifier: categorySourceIdentifier,
            name: categoryName
        )
        return ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 14) {
                ForEach(categories) { category in
                    let subcategories = catalog.children(of: category)
                    let selected = isSelected(category, matching: currentSelectedCategory)
                    Button {
                        isNoteFocused = false
                        if subcategories.isEmpty { chooseCategory(category) }
                        else { categoryParent = category }
                    } label: {
                        VStack(spacing: 6) {
                            ZStack(alignment: .bottomTrailing) {
                                CategoryIconView(assetName: category.displayAssetName, systemSymbol: category.displaySymbol)
                                .font(.system(size: 23, weight: .medium))
                                .frame(width: 28, height: 28)
                                .foregroundStyle(selected ? .white : Color(hex: "56585B"))
                                .frame(width: 48, height: 48)
                                .background(selected ? accent : Color(hex: "ECEDEE"), in: Circle())
                                if !subcategories.isEmpty {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 17, height: 17)
                                        .background(Color(hex: "686A6D"), in: Circle())
                                        .offset(x: 2, y: 2)
                                }
                            }
                            Text(selected ? (currentSelectedCategory?.name ?? category.name) : category.name)
                                .font(.system(size: 12))
                                .foregroundStyle(Color(hex: "4E5053"))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.tactile)
                    .accessibilityLabel(category.name)
                    .accessibilityIdentifier("category-\(category.name)")
                }
                Button { showsCategorySettings = true } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Color(hex: "74777B"))
                            .frame(width: 48, height: 48)
                            .background(Color(hex: "ECEDEE"), in: Circle())
                        Text("设置")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: "4E5053"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.tactile)
                .accessibilityLabel("分类设置")
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private var transferAccounts: some View {
        let sourceAccount = selectedAccount
        let destinationAccount = selectedDestinationAccount
        return VStack(spacing: 18) {
            if let sourceLedgerID = sourceAccount?.ledgerID,
               let destinationLedgerID = destinationAccount?.ledgerID,
               sourceLedgerID != destinationLedgerID {
                Text("跨账本转账")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.transfer)
                    .accessibilityIdentifier("cross-ledger-transfer-badge")
            }
            accountSelectionCard(
                title: "请选择转出账户",
                account: sourceAccount,
                picker: .sourceAccount
            )
            Button {
                let sourceID = accountID
                accountID = destinationAccountID
                destinationAccountID = sourceID
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color(hex: "66686A"))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.tactile)
            .accessibilityIdentifier("transaction-transfer-swap")
            accountSelectionCard(
                title: "请选择转入账户",
                account: destinationAccount,
                picker: .destinationAccount
            )
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
    }

    private func accountSelectionCard(title: String, account: TransactionAccountSnapshot?, picker: TransactionPicker) -> some View {
        Button {
            isNoteFocused = false
            presentedPicker = picker
        } label: {
            HStack(spacing: 14) {
                if let account {
                    LedgerAccountIconView(account: account, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name).font(.system(size: 17, weight: .semibold))
                        Text(MoneyValue.formatted(account.balanceMinor, currencyCode: account.currencyCode))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                } else {
                    Text(title).font(.system(size: 18, weight: .semibold))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color(hex: "C5C7C8"))
            }
            .padding(.horizontal, 18)
            .frame(height: 72)
            .background(.white, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.tactile)
    }

    private var quickActions: some View {
        let currentAccount = kind != .transfer ? selectedAccount : nil
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                if kind != .transfer {
                    QuickActionChip(
                        title: currentAccount?.name ?? "选择账户",
                        symbol: "creditcard.fill",
                        tint: currentAccount.map { Color(hex: $0.colorHex) } ?? AppTheme.transfer
                    ) { presentedPicker = .sourceAccount }
                    .accessibilityIdentifier("transaction-source-account-picker")
                }
                if kind == .expense {
                    QuickActionChip(title: metadata.isReimbursable ? "待报销" : "报销", symbol: "circle", tint: AppTheme.blue) {
                        quickAction = .reimbursement
                    }
                    .accessibilityIdentifier("transaction-reimbursement")
                }
                QuickActionChip(title: metadata.discountMinor.map { "优惠 ¥\(MoneyValue.decimalString($0))" } ?? "优惠", symbol: "gift.fill", tint: AppTheme.income) {
                    quickAction = .discount
                }
                .accessibilityIdentifier("transaction-discount")
                if kind == .transfer {
                    QuickActionChip(title: metadata.feeMinor.map { "手续费 ¥\(MoneyValue.decimalString($0))" } ?? "手续费", symbol: "percent", tint: AppTheme.expense) {
                        quickAction = .fee
                    }
                }
                QuickActionChip(title: metadata.imagePaths.isEmpty ? "图片" : "图片 \(metadata.imagePaths.count)", symbol: "photo.fill", tint: Color(hex: "FF9500")) {
                    quickAction = .images
                }
                .accessibilityIdentifier("transaction-images")
                QuickActionChip(title: metadata.tags.isEmpty ? "标签" : "标签 \(metadata.tags.count)", symbol: "tag.fill", tint: Color(hex: "1BA6AE")) {
                    quickAction = .tags
                }
                .accessibilityIdentifier("transaction-tags")
                Button(action: {}) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 22))
                        .foregroundStyle(Color(hex: "505255"))
                        .frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, 10)
        }
        .accessibilityIdentifier("transaction-quick-actions")
        .frame(height: 42)
    }

    private func applyDefaults() {
        if !catalog.isReady { catalog.refresh(from: modelContext) }
        if accountID == nil { accountID = selectableAccounts.first?.id }
        if entry == nil, template == nil, (categoryName.isEmpty || selectedCategory == nil) {
            if let category = visibleCategories.first { chooseCategory(category) }
            else { categoryName = kind == .income ? "工资" : "餐饮" }
        }
    }

    private func chooseCategory(_ category: TransactionCategorySnapshot) {
        isNoteFocused = false
        categoryName = category.name.trimmingCharacters(in: .whitespacesAndNewlines)
        categorySourceIdentifier = category.sourceIdentifier
    }

    private func updateKeyboardHeight(_ notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        let bounds = window?.bounds ?? UIScreen.main.bounds
        let converted = window.map { $0.convert(frame, from: nil) } ?? frame
        let overlap = bounds.intersection(converted).height
        withAnimation(.easeOut(duration: duration)) {
            keyboardHeight = overlap < 40 ? 0 : overlap
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        guard let minorUnits = amountInput.resolvedAmountMinor(), minorUnits >= 0 else {
            validationMessage = "请输入有效金额"
            return
        }
        let discountMinor = kind == .transfer ? 0 : max(0, metadata.discountMinor ?? 0)
        if minorUnits >= 0 {
            guard discountMinor <= minorUnits else {
                validationMessage = "优惠金额不能大于原价"
                return
            }
        }
        let paidMinor = minorUnits >= 0 ? (minorUnits - discountMinor) : minorUnits
        guard let sourceSnapshot = selectableAccounts.first(where: { $0.id == accountID }),
              let source = liveAccount(id: sourceSnapshot.id) else {
            validationMessage = kind == .transfer ? "请选择转出账户" : "请选择账户"
            return
        }
        if kind == .transfer {
            guard let destinationSnapshot = destinationAccounts.first(where: { $0.id == destinationAccountID }) else {
                validationMessage = "请选择转入账户"
                return
            }
            guard destinationSnapshot.id != sourceSnapshot.id else {
                validationMessage = "转入和转出账户不能相同"
                return
            }
        }

        do {
            let destination = destinationAccountID.flatMap(liveAccount(id:))
            var affectedAccountIDs = Set<UUID>()
            if let entry {
                for posting in entry.postings {
                    if let id = posting.accountIdentifier ?? posting.account?.id {
                        affectedAccountIDs.insert(id)
                    }
                }
            }
            affectedAccountIDs.insert(source.id)
            if let destination {
                affectedAccountIDs.insert(destination.id)
            }

            let chosenLedger = source.ledger ?? liveLedger(id: selectedLedgerID)
            _ = try TransactionWriter.save(
                draft: TransactionDraft(
                    kind: kind,
                    amountMinor: paidMinor,
                    originalAmountMinor: discountMinor > 0 ? minorUnits : nil,
                    discountMinor: discountMinor > 0 ? discountMinor : nil,
                    categoryName: kind == .transfer ? "账户转账" : categoryName,
                    categorySourceIdentifier: kind == .transfer ? nil : categorySourceIdentifier,
                    note: noteDraft.text.trimmingCharacters(in: .whitespacesAndNewlines),
                    occurredAt: occurredAt,
                    sourceAccount: source,
                    destinationAccount: destination,
                    transferFeeMinor: kind == .transfer ? metadata.feeMinor : nil,
                    ledger: chosenLedger
                ),
                editing: entry,
                metadata: metadata,
                in: modelContext
            )
            closeEditor()
            let affected = affectedAccountIDs
            let context = modelContext
            let catalogRef = catalog
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    catalogRef.refreshAccountBalances(affectedIDs: affected, in: context)
                }
            }
        } catch {
            validationMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    private func liveAccount(id: UUID) -> Account? {
        let target = id
        var descriptor = FetchDescriptor<Account>(predicate: #Predicate { $0.id == target })
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    private func liveLedger(id: UUID?) -> Ledger? {
        guard let id else { return nil }
        let target = id
        var descriptor = FetchDescriptor<Ledger>(predicate: #Predicate { $0.id == target })
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }
}

enum ExpressionToken: Equatable {
    case number(Decimal)
    case op(ArithmeticOperation)
}

enum ArithmeticOperation: String, CaseIterable {
    case add = "+"
    case subtract = "-"
    case multiply = "×"
    case divide = "÷"

    func apply(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        switch self {
        case .add:
            return lhs + rhs
        case .subtract:
            return lhs - rhs
        case .multiply:
            return lhs * rhs
        case .divide:
            guard rhs != 0 else { return nil }
            return lhs / rhs
        }
    }
}

@Observable
final class TransactionAmountInput {
    var amount: String
    var isInitialEditState: Bool = false
    private(set) var currentOperand: String = ""
    private(set) var formulaDisplay: String = ""
    private(set) var tokens: [ExpressionToken] = []
    private var shouldResetOnNextDigit: Bool = false

    var isCalculating: Bool {
        !tokens.isEmpty
    }

    private static let decimalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = false
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    init(amount: String, isInitialEdit: Bool = false) {
        self.amount = amount
        self.currentOperand = amount
        self.formulaDisplay = ""
        self.tokens = []
        self.shouldResetOnNextDigit = false
        self.isInitialEditState = isInitialEdit && !amount.isEmpty
    }

    func handle(_ key: String) {
        switch key {
        case "0"..."9":
            appendDigit(key)
        case ".":
            appendDecimalPoint()
        case "delete":
            delete()
        case "+":
            pushOperator(.add)
        case "-":
            handleMinus()
        case "× ÷":
            handleMultiplyDivide()
        case "=":
            evaluate()
        default:
            break
        }
    }

    func resolvedAmountMinor() -> Int64? {
        if isCalculating {
            evaluate()
        }
        return MoneyValue.minorUnits(from: amount, allowsNegative: true)
    }

    func evaluate() {
        guard !tokens.isEmpty else { return }

        var allTokens = tokens
        if !currentOperand.isEmpty, let current = parseDecimal(currentOperand) {
            allTokens.append(.number(current))
        }

        if let result = Self.evaluateTokens(allTokens) {
            let formatted = formatDecimal(result)
            amount = formatted
            currentOperand = formatted
            tokens = []
            formulaDisplay = ""
            shouldResetOnNextDigit = true
            isInitialEditState = false
        }
    }

    func clearOperation() {
        tokens = []
        formulaDisplay = ""
        shouldResetOnNextDigit = false
        isInitialEditState = false
        amount = currentOperand
    }

    func clearAll() {
        tokens = []
        currentOperand = "0"
        formulaDisplay = ""
        amount = "0"
        shouldResetOnNextDigit = false
        isInitialEditState = false
    }

    func reset() {
        tokens = []
        currentOperand = ""
        formulaDisplay = ""
        amount = ""
        shouldResetOnNextDigit = false
        isInitialEditState = false
    }

    func toggleSign() {
        shouldResetOnNextDigit = false
        isInitialEditState = false
        if currentOperand.hasPrefix("-") {
            currentOperand.removeFirst()
            if currentOperand.isEmpty { currentOperand = "0" }
        } else if !currentOperand.isEmpty && currentOperand != "0" {
            currentOperand = "-" + currentOperand
        } else {
            currentOperand = "-"
        }
        updateState()
    }

    private func appendDigit(_ digit: String) {
        if isInitialEditState || shouldResetOnNextDigit {
            currentOperand = ""
            isInitialEditState = false
            shouldResetOnNextDigit = false
        }

        let parts = currentOperand.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts[1].count < 2 else { return }

        if currentOperand == "0" || currentOperand.isEmpty {
            currentOperand = digit
        } else if currentOperand == "-0" || currentOperand == "-" {
            currentOperand = "-" + digit
        } else if currentOperand.count < 12 {
            currentOperand.append(digit)
        }
        updateState()
    }

    private func appendDecimalPoint() {
        if isInitialEditState || shouldResetOnNextDigit {
            currentOperand = ""
            isInitialEditState = false
            shouldResetOnNextDigit = false
        }

        if currentOperand.isEmpty || currentOperand == "0" {
            currentOperand = "0."
        } else if currentOperand == "-" {
            currentOperand = "-0."
        } else if !currentOperand.contains(".") {
            currentOperand.append(".")
        }
        updateState()
    }

    private func handleMinus() {
        shouldResetOnNextDigit = false
        isInitialEditState = false

        // 如果当前未开始算式，且当前输入为空、0 或负号，单按 - 直接开启负数录入
        if tokens.isEmpty && (currentOperand.isEmpty || currentOperand == "0" || currentOperand == "0.00" || currentOperand == "-") {
            currentOperand = "-"
            amount = "-"
            formulaDisplay = ""
            return
        }
        pushOperator(.subtract)
    }

    private func handleMultiplyDivide() {
        shouldResetOnNextDigit = false
        isInitialEditState = false

        if currentOperand.isEmpty, case .op(let currentOp) = tokens.last {
            if currentOp == .multiply {
                tokens[tokens.count - 1] = .op(.divide)
                updateState()
                return
            } else if currentOp == .divide {
                tokens[tokens.count - 1] = .op(.multiply)
                updateState()
                return
            }
        }
        pushOperator(.multiply)
    }

    private func pushOperator(_ op: ArithmeticOperation) {
        shouldResetOnNextDigit = false
        isInitialEditState = false

        if currentOperand.isEmpty {
            // 如果刚输入完上一个运算符，连续点击运算符则直接替换
            if case .op = tokens.last {
                tokens[tokens.count - 1] = .op(op)
                updateState()
                return
            } else if tokens.isEmpty {
                // 如果尚未开始算式且无当前输入，以当前 amount (或 0) 作为第一个操作数
                let baseDecimal = parseDecimal(amount) ?? Decimal(0)
                tokens.append(.number(baseDecimal))
                tokens.append(.op(op))
                currentOperand = ""
                updateState()
                return
            }
        }

        if let current = parseDecimal(currentOperand) {
            tokens.append(.number(current))
            tokens.append(.op(op))
            currentOperand = ""
            updateState()
        }
    }

    private func delete() {
        if isInitialEditState {
            isInitialEditState = false
            clearAll()
            return
        }
        shouldResetOnNextDigit = false

        if !currentOperand.isEmpty {
            currentOperand.removeLast()
            if currentOperand == "-" || currentOperand == "-0" {
                currentOperand = ""
            }
            updateState()
            return
        }

        // 如果 currentOperand 为空，且有 tokens，撤销上一级 token
        if !tokens.isEmpty {
            let lastToken = tokens.removeLast()
            switch lastToken {
            case .op:
                // 撤销了操作符，把前面的数字恢复到 currentOperand 中继续编辑
                if let previousToken = tokens.popLast() {
                    switch previousToken {
                    case .number(let d):
                        currentOperand = formatDecimal(d)
                    case .op:
                        break
                    }
                }
            case .number(let d):
                currentOperand = formatDecimal(d)
            }
            updateState()
        }
    }

    private func updateState() {
        if !tokens.isEmpty {
            // 正在进行多笔运算：上方公式栏展示完整未折算算式（如 3 + 3 + 3）
            var str = ""
            for token in tokens {
                switch token {
                case .number(let d):
                    str += "\(formatDecimal(d)) "
                case .op(let op):
                    str += "\(op.rawValue) "
                }
            }
            if !currentOperand.isEmpty {
                str += currentOperand
            }
            formulaDisplay = str.trimmingCharacters(in: .whitespaces)

            // 主金额处实时汇总计算当前已录入的运算结果（如 3+3 时展示 6）
            var evalTokens = tokens
            if !currentOperand.isEmpty, let d = parseDecimal(currentOperand) {
                evalTokens.append(.number(d))
            }
            if let result = Self.evaluateTokens(evalTokens) {
                amount = formatDecimal(result)
            }
        } else {
            // 未开始运算时，不展示上方灰色公式行
            formulaDisplay = ""
            amount = currentOperand
        }
    }

    static func evaluateTokens(_ tokens: [ExpressionToken]) -> Decimal? {
        guard !tokens.isEmpty else { return nil }

        var numbers: [Decimal] = []
        var operators: [ArithmeticOperation] = []

        for token in tokens {
            switch token {
            case .number(let d):
                numbers.append(d)
            case .op(let op):
                operators.append(op)
            }
        }

        guard !numbers.isEmpty else { return nil }

        // 如果末尾有多余的操作符（未输入第二操作数），忽略多余操作符
        if operators.count >= numbers.count {
            operators = Array(operators.prefix(numbers.count - 1))
        }

        // 第一轮：乘除运算优先（从左向右）
        var pass1Numbers: [Decimal] = [numbers[0]]
        var pass1Operators: [ArithmeticOperation] = []

        for i in 0..<operators.count {
            let op = operators[i]
            let nextNum = numbers[i + 1]

            if op == .multiply || op == .divide {
                guard let lastNum = pass1Numbers.popLast() else { return nil }
                if let res = op.apply(lastNum, nextNum) {
                    pass1Numbers.append(res)
                } else {
                    return nil // 除以 0 保护
                }
            } else {
                pass1Operators.append(op)
                pass1Numbers.append(nextNum)
            }
        }

        // 第二轮：加减运算（从左向右）
        guard !pass1Numbers.isEmpty else { return nil }
        var result = pass1Numbers[0]

        for i in 0..<pass1Operators.count {
            let op = pass1Operators[i]
            let nextNum = pass1Numbers[i + 1]
            if let res = op.apply(result, nextNum) {
                result = res
            }
        }

        return result
    }

    private func parseDecimal(_ str: String) -> Decimal? {
        let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
        guard !cleaned.isEmpty, cleaned != "-" else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    private func round2(_ value: Decimal) -> Decimal {
        var rounded = Decimal()
        var val = value
        NSDecimalRound(&rounded, &val, 2, .plain)
        return rounded
    }

    private func formatDecimal(_ value: Decimal) -> String {
        let rounded = round2(value)
        return Self.decimalFormatter.string(from: rounded as NSDecimalNumber) ?? "\(rounded)"
    }
}

private struct TransactionAmountDisplayRow: View {
    @Bindable var input: TransactionAmountInput
    let accent: Color

    var body: some View {
        VStack(spacing: 0) {
            if input.isCalculating && !input.formulaDisplay.isEmpty {
                Text(input.formulaDisplay)
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 2)
                    .accessibilityIdentifier("transaction-formula-display")
            }

            HStack(spacing: 4) {
                Text("¥")
                TextField("0.00", text: $input.amount)
                    .disabled(true)
                    .accessibilityIdentifier("transaction-amount-field")

                if !input.amount.isEmpty && input.amount != "0" {
                    Button {
                        input.clearAll()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Color(hex: "C4C5C8"))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("transaction-amount-clear-button")
                }
            }
            .font(.custom("DINAlternate-Bold", size: 34, relativeTo: .title))
            .monospacedDigit()
            .foregroundStyle(accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
        }
    }
}

private struct TransactionNoteSection: View {
    @Bindable var noteDraft: TransactionNoteDraft
    @Binding var occurredAt: Date
    @FocusState.Binding var isNoteFocused: Bool
    let onChooseDate: () -> Void

    private var isNoteExpanded: Bool {
        isNoteFocused || !noteDraft.text.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("点击填写备注", text: $noteDraft.text, axis: .vertical)
                .font(.system(size: 15))
                .lineLimit(isNoteExpanded ? 4 : 1)
                .focused($isNoteFocused)
                .submitLabel(.done)
                .onSubmit { isNoteFocused = false }
                // 多行 TextField 的完成键会插入换行符而不触发 onSubmit，
                // 因此通过捕获换行符来统一实现「完成=收起键盘」。
                .onChange(of: noteDraft.text) { _, newValue in
                    if newValue.contains("\n") {
                        noteDraft.text = newValue.replacingOccurrences(of: "\n", with: "")
                        isNoteFocused = false
                    }
                }
                .padding(.top, 8)
                .accessibilityIdentifier("transaction-note-field")

            HStack(spacing: 10) {
                Button(action: onChooseDate) {
                    Label(occurredAt.formatted(date: .numeric, time: .shortened), systemImage: "clock")
                        .font(.system(size: 14))
                        .foregroundStyle(Color(hex: "50545A"))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color(hex: "EFF1F2"), in: Capsule())
                }
                .accessibilityIdentifier("transaction-date-button")

                Spacer()

                Button {
                    isNoteFocused = false
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color(hex: "F2F3F4"), in: Circle())
                }
                .buttonStyle(.tactile)
                .opacity(isNoteFocused ? 1 : 0.35)
            }
            .padding(.top, isNoteExpanded ? 4 : 8)
        }
    }
}

private struct TransactionAmountPanel: View {
    let input: TransactionAmountInput
    let accent: Color
    @Binding var occurredAt: Date
    let noteDraft: TransactionNoteDraft
    @FocusState.Binding var isNoteFocused: Bool
    var sitsAboveKeyboard = false
    let onChooseDate: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TransactionAmountDisplayRow(input: input, accent: accent)

            Divider()

            TransactionNoteSection(
                noteDraft: noteDraft,
                occurredAt: $occurredAt,
                isNoteFocused: $isNoteFocused,
                onChooseDate: onChooseDate
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 16,
                bottomLeadingRadius: sitsAboveKeyboard ? 0 : 16,
                bottomTrailingRadius: sitsAboveKeyboard ? 0 : 16,
                topTrailingRadius: 16,
                style: .continuous
            )
            .fill(.white)
        )
        .padding(.horizontal, sitsAboveKeyboard ? 0 : 10)
        .padding(.top, 6)
        .padding(.bottom, sitsAboveKeyboard ? 0 : 6)
    }
}

private struct TransactionNumberKeyboard: View {
    let input: TransactionAmountInput
    let accent: Color
    let isSaving: Bool
    let onComplete: () -> Void

    private let rows = [
        ["1", "2", "3", "+"],
        ["4", "5", "6", "-"],
        ["7", "8", "9", "× ÷"],
        [".", "0", "delete", "action"]
    ]

    var body: some View {
        VStack(spacing: 5) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.self) { key in
                        keyButton(key: key)
                    }
                }
            }
        }
        .frame(height: 226)
        .padding(.horizontal, 10)
        .padding(.bottom, 7)
    }

    @ViewBuilder
    private func keyButton(key: String) -> some View {
        if key == "action" {
            TransactionKeyboardActionKey(
                input: input,
                accent: accent,
                isSaving: isSaving,
                onComplete: onComplete
            )
        } else {
            let isMultiplyDivide = key == "× ÷"
            let isPlus = key == "+"
            let isMinus = key == "-"
            let isOperator = isPlus || isMinus || isMultiplyDivide

            Button {
                input.handle(key)
            } label: {
                Group {
                    if key == "delete" {
                        Image(systemName: "delete.left.fill")
                            .font(.system(size: 21))
                            .foregroundStyle(Color(hex: "35404B"))
                    } else if isMultiplyDivide {
                        HStack(spacing: 4) {
                            Text("×")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(Color(hex: "35404B"))
                            Text("÷")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(Color(hex: "35404B"))
                        }
                    } else {
                        Text(key)
                            .font(.system(size: 24, weight: isOperator ? .semibold : .regular))
                            .foregroundStyle(Color(hex: "35404B"))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white)
                        .shadow(color: Color.black.opacity(0.04), radius: 1, x: 0, y: 1)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color(hex: "E5E7EB"), lineWidth: 0.8)
                )
            }
            .buttonStyle(.tactile)
            .disabled(isSaving)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4)
                    .onEnded { _ in
                        if key == "delete" {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            input.clearAll()
                        } else if key == "-" {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            input.toggleSign()
                        }
                    }
            )
            .accessibilityIdentifier(key == "× ÷" ? "transaction-key-×÷" : "transaction-key-\(key)")
        }
    }
}

private struct TransactionKeyboardActionKey: View {
    let input: TransactionAmountInput
    let accent: Color
    let isSaving: Bool
    let onComplete: () -> Void

    var body: some View {
        let isCalculating = input.isCalculating
        Button {
            if isCalculating {
                input.evaluate()
            } else {
                onComplete()
            }
        } label: {
            Text(isCalculating ? "=" : "完成")
                .font(.system(size: isCalculating ? 28 : 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color(hex: "E5E7EB"), lineWidth: 0.8)
                )
        }
        .buttonStyle(.tactile)
        .disabled(isSaving)
        .accessibilityIdentifier(isCalculating ? "transaction-key-equals" : "save-transaction-button")
    }
}

private struct CategorySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]
    let kind: EntryKind
    let ledgerID: UUID?
    @State private var editingCategory: LedgerCategory?
    @State private var isAdding = false

    private var visibleCategories: [LedgerCategory] {
        categories.filter {
            !$0.isArchived && $0.kind == kind && $0.sourceLevel == 0
                && (ledgerID == nil || $0.ledger?.id == ledgerID)
        }
    }

    var body: some View {
        let parentNamesBySourceID: [String: String] = categories.reduce(into: [:]) { result, item in
            if let sourceID = item.sourceIdentifier, result[sourceID] == nil {
                result[sourceID] = item.name
            }
        }
        let childCountsByParentID: [String: Int] = categories.reduce(into: [:]) { result, item in
            guard !item.isArchived,
                  let parentID = item.parentSourceIdentifier,
                  ledgerID == nil || item.ledger?.id == ledgerID else { return }
            result[parentID, default: 0] += 1
        }
        return NavigationStack {
            List {
                ForEach(visibleCategories) { category in
                    Button { editingCategory = category } label: {
                        HStack(spacing: 14) {
                            let parentName = category.parentSourceIdentifier.flatMap { parentNamesBySourceID[$0] }
                            let icon = CategorySymbolResolver.icon(
                                for: category.name,
                                parentName: parentName,
                                sourceIdentifier: category.sourceIdentifier,
                                storedSymbol: category.systemSymbol,
                                kind: category.kind
                            )
                            CategoryIconView(assetName: icon.assetName, systemSymbol: icon.systemSymbol)
                                .frame(width: 22, height: 22)
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Color(hex: category.colorHex), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(category.name).foregroundStyle(.primary)
                                let count = category.sourceIdentifier.flatMap { childCountsByParentID[$0] } ?? 0
                                if count > 0 {
                                    Text("\(count) 个二级分类").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.tactile)
                    .swipeActions {
                        Button("停用", role: .destructive) {
                            category.isArchived = true
                            try? modelContext.save()
                        }
                    }
                }
                .onMove(perform: moveCategories)
            }
            .navigationTitle("分类设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button { isAdding = true } label: { Label("新增分类", systemImage: "plus.circle.fill") }
                }
            }
        }
        .sheet(item: $editingCategory) { category in
            CategoryEditSheet(category: category)
        }
        .sheet(isPresented: $isAdding) {
            CategoryEditSheet(category: nil, kind: kind, ledger: categories.first(where: { $0.ledger?.id == ledgerID })?.ledger)
        }
    }

    private func moveCategories(from offsets: IndexSet, to destination: Int) {
        var ordered = visibleCategories
        ordered.move(fromOffsets: offsets, toOffset: destination)
        for (index, category) in ordered.enumerated() { category.sortOrder = index }
        try? modelContext.save()
    }
}

private struct CategoryEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let category: LedgerCategory?
    let kind: EntryKind
    let ledger: Ledger?

    @State private var name: String
    @State private var symbol: String
    @State private var childName = ""

    init(category: LedgerCategory?, kind: EntryKind? = nil, ledger: Ledger? = nil) {
        self.category = category
        self.kind = category?.kind ?? kind ?? .expense
        self.ledger = category?.ledger ?? ledger
        _name = State(initialValue: category?.name ?? "")
        _symbol = State(initialValue: category?.systemSymbol ?? "receipt")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("一级分类") {
                    TextField("分类名称", text: $name)
                    TextField("SF Symbol", text: $symbol)
                }
                if let category, category.sourceIdentifier != nil {
                    Section("新增二级分类") {
                        TextField("二级分类名称", text: $childName)
                        Button("添加") { addChild(to: category) }
                            .disabled(childName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(category == nil ? "新增分类" : "编辑分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let category {
            category.name = cleanName
            category.systemSymbol = UIImage(systemName: symbol) == nil ? "receipt" : symbol
        } else {
            modelContext.insert(LedgerCategory(
                sourceIdentifier: UUID().uuidString,
                sourceLevel: 0,
                name: cleanName,
                kind: kind,
                systemSymbol: UIImage(systemName: symbol) == nil ? "receipt" : symbol,
                colorHex: kind == .income ? "F66052" : "27C76F",
                sortOrder: Int.max,
                ledger: ledger
            ))
        }
        try? modelContext.save()
        dismiss()
    }

    private func addChild(to parent: LedgerCategory) {
        let cleanName = childName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, let parentIdentifier = parent.sourceIdentifier else { return }
        modelContext.insert(LedgerCategory(
            sourceIdentifier: UUID().uuidString,
            parentSourceIdentifier: parentIdentifier,
            sourceLevel: 1,
            name: cleanName,
            kind: parent.kind,
            systemSymbol: parent.systemSymbol,
            colorHex: parent.colorHex,
            sortOrder: Int.max,
            ledger: parent.ledger
        ))
        try? modelContext.save()
        childName = ""
    }
}

private struct CategoryChildrenSheet: View {
    @Environment(\.dismiss) private var dismiss
    let parent: TransactionCategorySnapshot
    let children: [TransactionCategorySnapshot]
    let onSelect: (TransactionCategorySnapshot) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(children) { category in
                        Button {
                            onSelect(category)
                            dismiss()
                        } label: {
                            VStack(spacing: 8) {
                                CategoryIconView(assetName: category.displayAssetName, systemSymbol: category.displaySymbol)
                                .font(.system(size: 22, weight: .medium))
                                .frame(width: 28, height: 28)
                                .foregroundStyle(Color(hex: "56585B"))
                                .frame(width: 50, height: 50)
                                .background(Color(hex: "ECEDEE"), in: Circle())
                                Text(category.name.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .font(.system(size: 13))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.tactile)
                        .accessibilityIdentifier("subcategory-\(category.name.trimmingCharacters(in: .whitespacesAndNewlines))")
                    }
                }
                .padding(20)
            }
            .background(AppTheme.canvas)
            .navigationTitle(parent.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct TransactionQuickActionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let action: TransactionQuickAction
    @Binding var metadata: TransactionMetadata

    @State private var amount = ""
    @State private var searchText = ""
    @State private var cachedTags: [String] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var errorMessage: String?

    private var filteredTags: [String] {
        guard !searchText.isEmpty else { return cachedTags }
        return cachedTags.filter { $0.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch action {
                case .reimbursement: reimbursementContent
                case .discount, .fee: amountContent
                case .images: imagesContent
                case .tags: tagsContent
                }
            }
            .background(AppTheme.canvas)
            .navigationTitle(action.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .foregroundStyle(.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        applyAmountIfNeeded()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("transaction-quick-action-done")
                }
            }
        }
        .presentationDetents(action == .images || action == .tags ? [.large] : [action == .reimbursement ? .medium : .fraction(0.62)])
        .onAppear {
            switch action {
            case .discount: amount = metadata.discountMinor.map(MoneyValue.decimalString) ?? ""
            case .fee: amount = metadata.feeMinor.map(MoneyValue.decimalString) ?? ""
            case .tags: cachedTags = TransactionMetadataStore.availableTags()
            default: break
            }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await importPhotos(items) }
        }
        .alert("无法添加图片", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var reimbursementContent: some View {
        Form {
            Toggle("这笔支出需要报销", isOn: $metadata.isReimbursable)
            if metadata.isReimbursable {
                Section("报销备注") {
                    TextField("可选", text: $metadata.reimbursementNote, axis: .vertical)
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var amountContent: some View {
        VStack(spacing: 10) {
            HStack {
                Text("¥")
                Text(amount.isEmpty ? (action == .discount ? "请输入优惠" : "请输入手续费") : amount)
                    .foregroundStyle(amount.isEmpty ? Color.secondary : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("transaction-extra-amount")
                if !amount.isEmpty {
                    Button { amount = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 24))
            .padding(16)
            .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            ExtraAmountKeyboard(amount: $amount) {
                applyAmountIfNeeded()
                dismiss()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var tagsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                TextField("搜索或创建标签", text: $searchText)
                    .accessibilityIdentifier("transaction-tag-search")
                    .font(.system(size: 17))
                    .padding(14)
                    .background(Color(hex: "F0F2F2"), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedSearch.isEmpty,
                   !cachedTags.contains(trimmedSearch) {
                    Button {
                        toggleTag(trimmedSearch)
                        searchText = ""
                    } label: {
                        Label("创建标签“\(trimmedSearch)”", systemImage: "plus.circle.fill")
                    }
                }

                Text("默认分组（\(filteredTags.count)）")
                    .font(.headline)
                    .foregroundStyle(.secondary)

                FlowLayout(spacing: 10) {
                    ForEach(filteredTags, id: \.self) { tag in
                        Button { toggleTag(tag) } label: {
                            HStack(spacing: 5) {
                                Text(tag)
                                if metadata.tags.contains(tag) { Image(systemName: "checkmark") }
                            }
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(metadata.tags.contains(tag) ? .white : .secondary)
                            .padding(.horizontal, 12)
                            .frame(height: 35)
                            .background(metadata.tags.contains(tag) ? AppTheme.blue : Color(hex: "F0F1F1"), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.tactile)
                    }
                }
            }
            .padding(16)
        }
        .background(.white)
    }

    private var imagesContent: some View {
        ScrollView {
            VStack(spacing: 18) {
                PhotosPicker(selection: $photoItems, maxSelectionCount: 9, matching: .images) {
                    Label("从相册选择图片", systemImage: "photo.badge.plus")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Color(hex: "FF9500"), in: RoundedRectangle(cornerRadius: 13))
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(metadata.imagePaths, id: \.self) { path in
                        ZStack(alignment: .topTrailing) {
                            TransactionAttachmentImage(path: path)
                                .frame(height: 105)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            Button {
                                metadata.imagePaths.removeAll { $0 == path }
                                if path.hasPrefix("Temporary/") {
                                    TransactionMetadataStore.removeImage(at: path)
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 22))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.65))
                            }
                            .padding(5)
                        }
                    }
                }
                Spacer(minLength: 20)
            }
            .padding(16)
        }
    }

    private func applyAmountIfNeeded() {
        switch action {
        case .discount: metadata.discountMinor = positiveMinorUnits(from: amount)
        case .fee: metadata.feeMinor = positiveMinorUnits(from: amount)
        default: break
        }
    }

    private func positiveMinorUnits(from value: String) -> Int64? {
        guard let minor = MoneyValue.minorUnits(from: value), minor > 0 else { return nil }
        return minor
    }

    private func toggleTag(_ tag: String) {
        if metadata.tags.contains(tag) { metadata.tags.removeAll { $0 == tag } }
        else { metadata.tags.append(tag) }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        do {
            for item in items {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                let path = try await Task.detached(priority: .userInitiated) {
                    try TransactionMetadataStore.stageImage(data)
                }.value
                await MainActor.run { metadata.imagePaths.append(path) }
            }
            await MainActor.run { photoItems = [] }
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }
}

private struct ExtraAmountKeyboard: View {
    @Binding var amount: String
    let onComplete: () -> Void

    private let keys = ["1", "2", "3", "+ ×", "4", "5", "6", "- ÷", "7", "8", "9", "完成", ".", "0", "delete"]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(keys, id: \.self) { key in
                Button { handle(key) } label: {
                    Group {
                        if key == "delete" { Image(systemName: "delete.left.fill") }
                        else { Text(key) }
                    }
                    .font(.system(size: key == "完成" ? 19 : 24, weight: key == "完成" ? .bold : .regular))
                    .foregroundStyle(key == "完成" ? .white : Color(hex: "35404B"))
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(key == "完成" ? Color(hex: "FFB91D") : .white, in: RoundedRectangle(cornerRadius: 11))
                }
                .buttonStyle(.tactile)
                .accessibilityIdentifier("transaction-extra-key-\(key)")
            }
        }
    }

    private func handle(_ key: String) {
        switch key {
        case "0"..."9":
            let parts = amount.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 1 || parts[1].count < 2 else { return }
            if amount == "0" { amount = key } else if amount.count < 12 { amount.append(key) }
        case ".":
            if amount.isEmpty { amount = "0" }
            if !amount.contains(".") { amount.append(".") }
        case "delete":
            if !amount.isEmpty { amount.removeLast() }
        case "完成": onComplete()
        default: break
        }
    }
}

private enum TransactionAttachmentThumbnailCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 120
        return cache
    }()
    private static let lock = NSLock()
    private static var keysByPath: [String: Set<String>] = [:]

    static func thumbnail(for path: String, maxPixelSize: CGFloat) -> UIImage? {
        let pixelSize = max(1, Int(maxPixelSize.rounded()))
        let cacheKey = "\(path)#\(pixelSize)"
        if let cached = cache.object(forKey: cacheKey as NSString) {
            return cached
        }
        guard let url = TransactionMetadataStore.imageURL(for: path) else { return nil }
        let image = downsample(url: url, maxPixelSize: pixelSize) ?? UIImage(contentsOfFile: url.path)
        if let image {
            cache.setObject(image, forKey: cacheKey as NSString)
            lock.withLock {
                keysByPath[path, default: []].insert(cacheKey)
            }
        }
        return image
    }

    static func remove(for path: String) {
        let keys = lock.withLock { keysByPath.removeValue(forKey: path) } ?? []
        for key in keys {
            cache.removeObject(forKey: key as NSString)
        }
    }

    private static func downsample(url: URL, maxPixelSize: Int) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

private struct TransactionAttachmentImage: View {
    @Environment(\.displayScale) private var displayScale
    let path: String

    var body: some View {
        let maxPixelSize = 105 * max(displayScale, 1) * 2
        Group {
            if let image = TransactionAttachmentThumbnailCache.thumbnail(for: path, maxPixelSize: maxPixelSize) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: "ECEDEE"))
            }
        }
    }
}

private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        let width = proposal.width ?? 0
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width, height: y + rowHeight), points)
    }
}

private enum TransactionPicker: String, Identifiable {
    case sourceAccount
    case destinationAccount
    var id: String { rawValue }
}

private struct QuickActionChip: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary)
                .labelStyle(.titleAndIcon)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.tactile)
        .tint(tint)
    }
}

private struct AccountPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    let title: String
    let accounts: [TransactionAccountSnapshot]
    let selectedID: UUID?
    let onSelect: (UUID) -> Void

    private var filteredAccounts: [TransactionAccountSnapshot] {
        searchText.isEmpty ? accounts : accounts.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List(filteredAccounts) { account in
                Button {
                    onSelect(account.id)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        LedgerAccountIconView(account: account, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.name).fontWeight(.semibold)
                            Text(account.typeName).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(MoneyValue.formatted(account.balanceMinor, currencyCode: account.currencyCode))
                            .foregroundStyle(.primary)
                        if account.id == selectedID {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.blue)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.tactile)
            }
            .searchable(text: $searchText, prompt: "请输入账户名称")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct TransactionDatePickerCard: View {
    @Binding var date: Date
    var onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.clear
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }

            VStack(spacing: 0) {
                Text("选择时间")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 18)

                DatePicker("账单时间", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(20)

                HStack {
                    Spacer()
                    Button {
                        onDismiss()
                    } label: {
                        Text("完成")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.blue)
                            .padding(.horizontal, 22)
                            .frame(height: 40)
                            .background(AppTheme.canvas, in: Capsule())
                    }
                    .buttonStyle(.tactile)
                    .accessibilityIdentifier("transaction-date-picker-confirm")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            }
            .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 28, y: 12)
            .padding(.horizontal, 24)
        }
    }
}

struct TransactionDraft {
    let kind: EntryKind
    let sourceIdentifier: String?
    let amountMinor: Int64
    let originalAmountMinor: Int64?
    let discountMinor: Int64?
    let categoryName: String
    let categorySourceIdentifier: String?
    let note: String
    let occurredAt: Date
    let sourceAccount: Account
    let destinationAccount: Account?
    let transferFeeMinor: Int64?
    let ledger: Ledger?

    init(
        kind: EntryKind,
        sourceIdentifier: String? = nil,
        amountMinor: Int64,
        originalAmountMinor: Int64? = nil,
        discountMinor: Int64? = nil,
        categoryName: String,
        categorySourceIdentifier: String?,
        note: String,
        occurredAt: Date,
        sourceAccount: Account,
        destinationAccount: Account?,
        transferFeeMinor: Int64? = nil,
        ledger: Ledger?
    ) {
        self.kind = kind
        self.sourceIdentifier = sourceIdentifier
        self.amountMinor = amountMinor
        self.originalAmountMinor = originalAmountMinor
        self.discountMinor = discountMinor
        self.categoryName = categoryName
        self.categorySourceIdentifier = categorySourceIdentifier
        self.note = note
        self.occurredAt = occurredAt
        self.sourceAccount = sourceAccount
        self.destinationAccount = destinationAccount
        self.transferFeeMinor = transferFeeMinor
        self.ledger = ledger
    }
}

enum TransactionWriter {
    private static let writeLock = NSRecursiveLock()

    @discardableResult
    static func save(
        draft: TransactionDraft,
        editing entry: LedgerEntry? = nil,
        metadata: TransactionMetadata? = nil,
        in context: ModelContext,
        persist: (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> LedgerEntry {
        let trace = PerformanceTrace.begin("LedgerSave")
        defer { trace.end() }
        writeLock.lock()
        defer { writeLock.unlock() }
        if let entry { try TransactionMetadataJournal.recover(entryID: entry.id, in: context) }
        guard let sourceLedger = draft.sourceAccount.ledger else {
            throw TransactionWriteError.missingAccountLedger
        }
        if let requestedLedger = draft.ledger, requestedLedger.id != sourceLedger.id {
            throw TransactionWriteError.accountLedgerMismatch
        }
        if draft.kind == .transfer {
            guard let destination = draft.destinationAccount,
                  destination.id != draft.sourceAccount.id else {
                throw TransactionWriteError.invalidTransfer
            }
            guard destination.ledger != nil else {
                throw TransactionWriteError.missingAccountLedger
            }
            guard destination.currencyCode == draft.sourceAccount.currencyCode else {
                throw TransactionWriteError.currencyMismatch
            }
        } else if draft.destinationAccount != nil {
            throw TransactionWriteError.unexpectedDestinationAccount
        }

        let entryID = entry?.id ?? UUID()
        let writeTimestamp = Date.now
        // Constructing a model with a managed relationship can insert it implicitly.
        // Prepare attachments before even constructing the new LedgerEntry.
        let intent: TransactionMetadataJournal.Record? = try metadata.flatMap { metadata in
            if entry == nil && metadata.isEmpty { return nil }
            return try TransactionMetadataJournal.prepare(entryID: entryID, expectedUpdatedAt: writeTimestamp, metadata: metadata)
        }
        let target = entry ?? LedgerEntry(
            id: entryID, sourceIdentifier: draft.sourceIdentifier, kind: draft.kind, amountMinor: draft.amountMinor
        )
        let previousSnapshot = entry.map { ChangeJournal.snapshot(for: $0) }
        let previousLedger = target.ledger
        let originalPostings = entry?.postings ?? []
        if entry == nil { context.insert(target) }

        let previousPostings = target.status == .confirmed ? originalPostings : []
        var affectedAccounts: [UUID: Account] = [:]
        for posting in previousPostings {
            if let account = posting.account { affectedAccounts[account.id] = account }
        }
        affectedAccounts[draft.sourceAccount.id] = draft.sourceAccount
        if let destination = draft.destinationAccount { affectedAccounts[destination.id] = destination }

        var startingBalances: [UUID: Int64] = [:]
        for (id, account) in affectedAccounts {
            startingBalances[id] = account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account)
        }
        var balanceDeltas: [UUID: Int64] = [:]
        for posting in previousPostings {
            if let account = posting.account { balanceDeltas[account.id, default: 0] -= posting.amountMinor }
        }

        for posting in originalPostings { context.delete(posting) }

        target.kind = draft.kind
        target.status = .confirmed
        target.sourceStatus = 0
        target.sourceType = sourceType(for: draft.kind)
        target.categorySourceIdentifier = draft.categorySourceIdentifier
        target.amountMinor = draft.amountMinor
        target.originalAmountMinor = draft.originalAmountMinor
        target.discountMinor = draft.discountMinor
        target.currencyCode = draft.sourceAccount.currencyCode
        target.categoryName = draft.categoryName
        if draft.kind == .transfer {
            target.accountDisplayText = "\(draft.sourceAccount.name) → \(draft.destinationAccount?.name ?? "未知账户")"
        } else {
            target.accountDisplayText = draft.sourceAccount.name
        }
        target.note = draft.note
        target.occurredAt = draft.occurredAt
        target.updatedAt = writeTimestamp
        if previousLedger?.id != sourceLedger.id { target.ledger = sourceLedger }

        switch draft.kind {
        case .expense:
            insertPosting(-draft.amountMinor, account: draft.sourceAccount, entry: target, in: context)
            balanceDeltas[draft.sourceAccount.id, default: 0] -= draft.amountMinor
        case .income, .refund:
            insertPosting(draft.amountMinor, account: draft.sourceAccount, entry: target, in: context)
            balanceDeltas[draft.sourceAccount.id, default: 0] += draft.amountMinor
        case .transfer:
            guard let destination = draft.destinationAccount,
                  destination.id != draft.sourceAccount.id else {
                throw TransactionWriteError.invalidTransfer
            }
            let feeMinor = max(0, draft.transferFeeMinor ?? 0)
            insertPosting(-(draft.amountMinor + feeMinor), account: draft.sourceAccount, entry: target, in: context)
            insertPosting(draft.amountMinor, account: destination, entry: target, in: context)
            balanceDeltas[draft.sourceAccount.id, default: 0] -= draft.amountMinor + feeMinor
            balanceDeltas[destination.id, default: 0] += draft.amountMinor
        case .adjustment:
            insertPosting(draft.amountMinor, account: draft.sourceAccount, entry: target, in: context)
            balanceDeltas[draft.sourceAccount.id, default: 0] += draft.amountMinor
        }

        for (id, account) in affectedAccounts {
            account.currentBalanceMinor = (startingBalances[id] ?? account.openingBalanceMinor) + balanceDeltas[id, default: 0]
        }

        // Write the durable intent (including copied attachments) before saving the database.
        // updatedAt is the commit marker used to distinguish a committed edit after a crash.
        let envelope: ChangeEnvelope
        do {
            envelope = try ChangeJournal.recordEntry(target, op: .upsert, in: context, notify: false)
            try persist(context)
        } catch {
            // Detach newly inserted inverse relationships before rollback so observed
            // wrappers cannot reinsert invalidated Posting objects on the next save.
            for posting in target.postings where !originalPostings.contains(where: { $0.id == posting.id }) {
                posting.account = nil
                posting.entry = nil
            }
            if entry == nil { target.ledger = nil }
            context.rollback()
            // SwiftData's observed model wrappers can retain changed scalar values
            // after rollback. Restore the values visible to the current UI as well.
            for (id, account) in affectedAccounts { account.currentBalanceMinor = startingBalances[id] }
            if let previousSnapshot {
                restore(target, from: previousSnapshot, ledger: previousLedger, postings: originalPostings)
                for posting in originalPostings {
                    posting.entry = target
                    if let id = posting.accountIdentifier { posting.account = affectedAccounts[id] }
                }
            }
            if let intent { try? TransactionMetadataJournal.discard(intent) }
            throw error
        }
        if let intent { TransactionMetadataJournal.finishCommitted(intent) }
        ChangeJournal.notifyLocalHandlers(envelope)
        Task { await GlobalSearchEngine.shared.invalidate() }
        return target
    }

    static func delete(_ entry: LedgerEntry, in context: ModelContext, persist: (ModelContext) throws -> Void = { try $0.save() }) throws {
        writeLock.lock()
        defer { writeLock.unlock() }
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        let intent = try TransactionMetadataJournal.prepare(entryID: entry.id, expectedUpdatedAt: nil, metadata: nil)
        let balances = entry.postings.compactMap { posting -> (Account, Int64)? in
            guard let account = posting.account else { return nil }
            return (account, account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account))
        }
        let envelope: ChangeEnvelope
        do {
            if entry.status == .confirmed {
                for posting in entry.postings {
                    guard let account = posting.account else { continue }
                    let currentBalance = account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account)
                    account.currentBalanceMinor = currentBalance - posting.amountMinor
                }
            }
            envelope = try ChangeJournal.recordEntry(entry, op: .delete, in: context, notify: false)
            context.delete(entry)
            try persist(context)
        } catch {
            context.rollback()
            for (account, balance) in balances { account.currentBalanceMinor = balance }
            try? TransactionMetadataJournal.discard(intent)
            throw error
        }
        TransactionMetadataJournal.finishCommitted(intent)
        ChangeJournal.notifyLocalHandlers(envelope)
        Task { await GlobalSearchEngine.shared.invalidate() }
    }

    @discardableResult
    static func refund(
        from entry: LedgerEntry,
        amountMinor: Int64,
        note: String,
        in context: ModelContext
    ) throws -> LedgerEntry {
        writeLock.lock()
        defer { writeLock.unlock() }
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        guard entry.kind == .expense else { throw TransactionWriteError.refundNotAllowed }
        guard amountMinor > 0 else { throw TransactionWriteError.invalidRefundAmount }
        TransactionMetadataStore.ensureRefundIndexReady()
        let remaining = max(0, entry.amountMinor - TransactionMetadataStore.refundedMinor(for: entry.id))
        guard amountMinor <= remaining else { throw TransactionWriteError.refundExceedsRemaining }
        let sourceAccount = entry.postings.first(where: { $0.amountMinor < 0 })?.account
            ?? entry.postings.first?.account
        guard let sourceAccount else { throw TransactionWriteError.refundMissingAccount }

        var refundMetadata = TransactionMetadata()
        refundMetadata.relatedEntryID = entry.id
        refundMetadata.relatedAmountMinor = amountMinor
        let refund = try save(
            draft: TransactionDraft(
                kind: .refund,
                amountMinor: amountMinor,
                categoryName: "退款",
                categorySourceIdentifier: entry.categorySourceIdentifier,
                note: note,
                occurredAt: .now,
                sourceAccount: sourceAccount,
                destinationAccount: nil,
                ledger: entry.ledger
            ),
            metadata: refundMetadata,
            in: context
        )
        return refund
    }

    static func hide(_ entry: LedgerEntry, in context: ModelContext, persist: (ModelContext) throws -> Void = { try $0.save() }) throws {
        writeLock.lock()
        defer { writeLock.unlock() }
        try TransactionMetadataJournal.recover(entryID: entry.id, in: context)
        let snapshot = ChangeJournal.snapshot(for: entry)
        let ledger = entry.ledger
        let postings = entry.postings
        let balances = postings.compactMap { posting -> (Account, Int64)? in
            guard let account = posting.account else { return nil }
            return (account, account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account))
        }
        do {
            if entry.status == .confirmed {
                for posting in postings {
                    guard let account = posting.account else { continue }
                    let currentBalance = account.currentBalanceMinor ?? LedgerMath.balanceMinor(for: account)
                    account.currentBalanceMinor = currentBalance - posting.amountMinor
                }
            }
            for posting in postings { posting.entryStatusRaw = EntryStatus.voided.rawValue }
            entry.status = .voided
            entry.updatedAt = .now
            let envelope = try ChangeJournal.recordEntry(entry, op: .upsert, in: context, notify: false)
            try persist(context)
            ChangeJournal.notifyLocalHandlers(envelope)
        } catch {
            context.rollback()
            for (account, balance) in balances { account.currentBalanceMinor = balance }
            restore(entry, from: snapshot, ledger: ledger, postings: postings)
            for posting in postings { posting.entryStatusRaw = snapshot.statusRaw }
            throw error
        }
    }

    private static func restore(_ entry: LedgerEntry, from snapshot: EntrySnapshot, ledger: Ledger?, postings: [Posting]) {
        entry.kindRaw = snapshot.kindRaw
        entry.statusRaw = snapshot.statusRaw
        entry.sourceStatus = snapshot.sourceStatus
        entry.sourceType = snapshot.sourceType
        entry.categorySourceIdentifier = snapshot.categorySourceIdentifier
        entry.amountMinor = snapshot.amountMinor
        entry.originalAmountMinor = snapshot.originalAmountMinor
        entry.discountMinor = snapshot.discountMinor
        entry.currencyCode = snapshot.currencyCode
        entry.categoryName = snapshot.categoryName
        entry.accountDisplayText = snapshot.accountDisplayText
        entry.note = snapshot.note
        entry.occurredAt = snapshot.occurredAt
        entry.updatedAt = snapshot.updatedAt
        entry.ledger = ledger
        entry.postings = postings
    }

    private static func insertPosting(
        _ amountMinor: Int64,
        account: Account,
        entry: LedgerEntry,
        in context: ModelContext
    ) {
        let posting = Posting(
            amountMinor: amountMinor, currencyCode: account.currencyCode, createdAt: entry.occurredAt,
            accountIdentifier: account.id, entryIdentifier: entry.id, entryStatusRaw: entry.statusRaw,
            entryKindRaw: entry.kindRaw, entryCategoryName: entry.categoryName, occurredAt: entry.occurredAt
        )
        context.insert(posting)
        posting.account = account
        posting.entry = entry
    }

    private static func sourceType(for kind: EntryKind) -> Int {
        switch kind {
        case .expense: 0
        case .income: 1
        case .transfer: 3
        case .refund: 4
        case .adjustment: 5
        }
    }
}

enum TransactionWriteError: LocalizedError, Equatable {
    case invalidTransfer
    case missingAccountLedger
    case accountLedgerMismatch
    case currencyMismatch
    case unexpectedDestinationAccount
    case refundNotAllowed
    case refundExceedsRemaining
    case refundMissingAccount
    case invalidRefundAmount

    var errorDescription: String? {
        switch self {
        case .invalidTransfer: "转入和转出账户不能相同"
        case .missingAccountLedger: "所选账户没有所属账本"
        case .accountLedgerMismatch: "普通流水必须保存到所选账户所属账本"
        case .currencyMismatch: "暂不支持不同币种账户之间直接转账"
        case .unexpectedDestinationAccount: "非转账流水不能设置转入账户"
        case .refundNotAllowed: "只能对支出账单退款"
        case .refundExceedsRemaining: "退款金额不能超过剩余可退金额"
        case .refundMissingAccount: "原账单没有可退款账户"
        case .invalidRefundAmount: "请输入大于 0 的退款金额"
        }
    }
}

struct TransactionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var isEditing = false
    @State private var isDeleting = false
    @State private var showsDeleteConfirmation = false
    @State private var showsRefund = false
    @State private var showsCopyEditor = false
    @State private var errorMessage: String?
    @State private var metadata: TransactionMetadata

    let entry: LedgerEntry

    init(entry: LedgerEntry) {
        self.entry = entry
        _metadata = State(initialValue: TransactionMetadataStore.load(for: entry))
    }

    private var accountDescription: String {
        let postings = entry.postings.sorted { $0.amountMinor < $1.amountMinor }
        if entry.kind == .transfer {
            let source = postings.first(where: { $0.amountMinor < 0 })?.account?.name ?? "未知账户"
            let destination = postings.first(where: { $0.amountMinor > 0 })?.account?.name ?? "未知账户"
            return "\(source) → \(destination)"
        }
        return postings.first?.account?.name ?? "未关联账户"
    }

    var body: some View {
        Group {
            if isDeleting {
                ProgressView("正在删除…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        detailSection([
                            ("类型", entry.kind == .transfer ? "转账" : "（\(entry.kind.title)）\(entry.categoryName.isEmpty ? "未分类" : entry.categoryName)"),
                            ("账本", entry.ledger?.name ?? "默认账本")
                        ])

                        detailSection(amountRows)

                        detailSection(metadataRows)

                        if !metadata.imagePaths.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("图片").font(.headline)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                    ForEach(metadata.imagePaths, id: \.self) { path in
                                        TransactionAttachmentImage(path: path)
                                            .frame(height: 100)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                }
                            }
                            .padding(16)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(16)
                }
                .background(AppTheme.canvas)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    HStack(spacing: 10) {
                        detailAction(title: "复制", symbol: "doc.on.doc", tint: Color(hex: "8E8E93")) { showsCopyEditor = true }
                        detailAction(title: "编辑", symbol: "pencil", tint: AppTheme.blue) { isEditing = true }
                            .accessibilityIdentifier("edit-entry-button")
                        detailAction(title: "删除", symbol: "trash.fill", tint: .red) { showsDeleteConfirmation = true }
                            .accessibilityIdentifier("delete-entry-button")
                        if entry.kind == .expense {
                            detailAction(title: "退款", symbol: "cart.fill.badge.minus", tint: Color(hex: "F4A340")) { showsRefund = true }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .background(.bar)
                }
            }
        }
        .navigationTitle("账单详情")
        .sheet(isPresented: $isEditing) {
            TransactionEditorView(entry: entry)
        }
        .sheet(isPresented: $showsCopyEditor) {
            TransactionEditorView(template: entry)
        }
        .sheet(isPresented: $showsRefund) {
            RefundEditorSheet(entry: entry) {
                metadata = TransactionMetadataStore.load(for: entry)
            }
        }
        .onChange(of: isEditing) { _, editing in
            if !editing { metadata = TransactionMetadataStore.load(for: entry) }
        }
        .confirmationDialog("确定删除这笔账单？", isPresented: $showsDeleteConfirmation, titleVisibility: .visible) {
            Button("删除", role: .destructive, action: deleteEntry)
                .accessibilityIdentifier("确认删除账单")
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后，首页汇总和相关账户余额会同步更新。")
        }
        .alert("操作失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var amountRows: [(String, String)] {
        var rows: [(String, String)] = [
            ("时间", entry.occurredAt.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())),
            ("金额", MoneyValue.formatted(entry.amountMinor, currencyCode: entry.currencyCode))
        ]
        let refundedMinor = TransactionMetadataStore.refundedMinor(for: entry.id)
        if entry.kind == .expense, refundedMinor > 0 {
            rows.append(("已退款", MoneyValue.formatted(refundedMinor, currencyCode: entry.currencyCode)))
        }
        rows.append(("货币", currencyTitle))
        rows.append((entry.kind == .transfer ? "转出 / 转入" : "账户", accountDescription))
        return rows
    }

    private var currencyTitle: String {
        entry.currencyCode == "CNY" ? "人民币 (CNY)" : entry.currencyCode
    }

    private var metadataRows: [(String, String)] {
        var rows: [(String, String)] = [
            ("备注", entry.note.isEmpty ? "无" : entry.note),
            ("标签", metadata.tags.isEmpty ? "无" : metadata.tags.joined(separator: "、")),
            ("图片", metadata.imagePaths.isEmpty ? "无" : "\(metadata.imagePaths.count) 张")
        ]
        if metadata.isReimbursable {
            rows.append(("报销", metadata.reimbursementNote.isEmpty ? "待报销" : "待报销 · \(metadata.reimbursementNote)"))
        }
        if let discount = metadata.discountMinor {
            rows.append(("优惠", MoneyValue.formatted(discount, currencyCode: entry.currencyCode)))
        }
        if let fee = metadata.feeMinor {
            rows.append(("手续费", MoneyValue.formatted(fee, currencyCode: entry.currencyCode)))
        }
        return rows
    }

    private func detailAction(title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 25, weight: .semibold))
                Text(title).font(.system(size: 15, weight: .medium))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.tactile)
    }

    private func detailSection(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 14) {
                    Text(row.0)
                        .font(.system(size: 16))
                    Spacer()
                    Text(row.1)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: "CFD1D2"))
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 58)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.0)
                .accessibilityValue(row.1)
                .accessibilityIdentifier(row.0 == "金额" ? "transaction-detail-amount" : "transaction-detail-row-\(index)")
                if index != rows.count - 1 { Divider().padding(.leading, 18) }
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func deleteEntry() {
        isDeleting = true
        Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(100))
                try TransactionWriter.delete(entry, in: modelContext)
                dismiss()
            } catch {
                isDeleting = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct RefundEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let entry: LedgerEntry
    let onSaved: () -> Void

    @State private var amount = ""
    @State private var note = ""
    @State private var errorMessage: String?
    @State private var isSaving = false

    private var sourceAccount: Account? {
        entry.postings.first(where: { $0.amountMinor < 0 })?.account ?? entry.postings.first?.account
    }

    private var remainingMinor: Int64 {
        max(0, entry.amountMinor - TransactionMetadataStore.refundedMinor(for: entry.id))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("退款金额") {
                    HStack {
                        Text("¥")
                        TextField("0.00", text: $amount)
                            .keyboardType(.decimalPad)
                    }
                    Text("最多可退 \(MoneyValue.formatted(remainingMinor, currencyCode: entry.currencyCode))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("退款账户") {
                    Text(sourceAccount?.name ?? "原支付账户")
                }
                Section("备注") {
                    TextField("退款说明（可选）", text: $note, axis: .vertical)
                }
            }
            .navigationTitle("退款")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", action: save).disabled(isSaving)
                }
            }
        }
        .onAppear { amount = MoneyValue.decimalString(remainingMinor) }
        .alert("无法退款", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func save() {
        guard !isSaving else { return }
        guard let amountMinor = MoneyValue.minorUnits(from: amount), amountMinor > 0 else {
            errorMessage = "请输入大于 0 的退款金额"
            return
        }
        guard amountMinor <= remainingMinor else {
            errorMessage = "退款金额不能超过剩余可退金额"
            return
        }
        guard let sourceAccount else {
            errorMessage = "原账单没有可退款账户"
            return
        }
        isSaving = true
        do {
            _ = try TransactionWriter.refund(
                from: entry,
                amountMinor: amountMinor,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                in: modelContext
            )
            onSaved()
            dismiss()
        } catch {
            isSaving = false
            errorMessage = error.localizedDescription
        }
    }
}
