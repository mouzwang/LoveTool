import SwiftUI
import PhotosUI

struct MemoryEditor: View {
    let store: MemoryStore
    var existing: MemoryEntry?
    let onSave: (MemoryEntry) -> Void
    private enum Field: Hashable { case title, story }
    @FocusState private var focusedField: Field?
    @Environment(\.dismiss) private var dismiss
    @State private var session = UUID()
    @State private var initialized = false
    @State private var date = Date()
    @State private var dateWasSet = false
    @State private var place: MemoryPlace?
    @State private var title = ""
    @State private var story = ""
    @State private var kept: [UUID] = []
    @State private var photoOrder: [UUID] = []
    @State private var drafts: [MemoryDraftPhoto] = []
    @State private var cover: UUID?
    @State private var selections: [PhotosPickerItem] = []
    @State private var pickingCity = false
    @State private var importing = false
    @State private var saving = false
    @State private var progress = ""
    @State private var error: String?
    @State private var confirmRemoval: UUID?
    @State private var importTask: Task<Void, Never>?
    private var allIDs: [UUID] { photoOrder }
    private var capacity: Int { max(1, 30 - drafts.count) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(allIDs, id: \.self) { id in
                                VStack(spacing: 7) {
                                    MemoryPhotoView(url: photoURL(id), edge: 480).frame(width: 106, height: 120).clipShape(RoundedRectangle(cornerRadius: 12))
                                        .overlay(alignment: .topLeading) { if cover == id { Text("封面").font(.caption2.bold()).padding(5).background(AppTheme.memoryGold, in: Capsule()).foregroundStyle(AppTheme.memorySpace).padding(5) } }
                                    Menu {
                                        Button("设为封面") { cover = id }
                                        Button("向前移动") { move(id, offset: -1) }
                                        Button("向后移动") { move(id, offset: 1) }
                                        Button("移除照片", role: .destructive) { confirmRemoval = id }
                                    } label: { Label("调整", systemImage: "ellipsis.circle").font(.caption) }
                                    .accessibilityIdentifier("memory_adjust_\(allIDs.firstIndex(of: id) ?? 0)")
                                }
                            }
                        }.padding(.vertical, 5)
                    }
                    if drafts.count < 30 {
                        PhotosPicker(selection: $selections, maxSelectionCount: capacity, matching: .images, photoLibrary: .shared()) {
                            Label(allIDs.isEmpty ? "从相册选择照片" : "继续添加照片", systemImage: "photo.badge.plus")
                        }.accessibilityIdentifier("memory_photo_picker").disabled(importing || saving)
                    }
                    Text("\(allIDs.count) 张照片 · 一次最多添加 30 张").font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("memory_photo_count")
                    if importing || saving { ProgressView(progress).accessibilityIdentifier("memory_progress") }
                } header: { Text("收藏这一刻") }
                Section("时间与地点") {
                    DatePicker("回忆日期", selection: $date, displayedComponents: .date).accessibilityIdentifier("memory_date")
                        .onChange(of: date) { _, _ in dateWasSet = true }
                    Button { pickingCity = true } label: {
                        HStack { Label("城市", systemImage: "mappin.and.ellipse"); Spacer(); Text(place?.fullName ?? "选择城市").foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.caption) }
                    }.accessibilityIdentifier("memory_choose_city")
                }
                Section("写下我们的故事") {
                    TextField("标题（选填）", text: $title).focused($focusedField, equals: .title).accessibilityIdentifier("memory_title")
                    TextField("那天发生了什么？", text: $story, axis: .vertical).lineLimit(3...6).focused($focusedField, equals: .story).contentShape(Rectangle()).onTapGesture { focusedField = .story }.accessibilityIdentifier("memory_story")
                }
                Section { Text("照片仅保存在这台设备中，导入后即使删除相册原照片，也可以继续浏览回忆。").font(.footnote).foregroundStyle(.secondary) }
            }
            .disabled(saving)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existing == nil ? "添加回忆" : "编辑回忆").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { importTask?.cancel(); dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save() }.disabled(place == nil || allIDs.isEmpty || importing || saving).accessibilityIdentifier("memory_save") }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("完成") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
            }
            .sheet(isPresented: $pickingCity) { MemoryCityPicker(store: store) { place = $0 } }
            .alert("无法完成操作", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("好") { error = nil } } message: { Text(error ?? "") }
            .confirmationDialog("移除这张照片？", isPresented: Binding(get: { confirmRemoval != nil }, set: { if !$0 { confirmRemoval = nil } }), titleVisibility: .visible) {
                Button("移除照片", role: .destructive) {
                    guard let id = confirmRemoval else { return }
                    kept.removeAll { $0 == id }; drafts.removeAll { $0.id == id }; photoOrder.removeAll { $0 == id }
                    if cover == id { cover = allIDs.first }
                    confirmRemoval = nil
                }
            }
        }
        .preferredColorScheme(.dark).tint(AppTheme.memoryGold)
        .interactiveDismissDisabled(importing || saving)
        .onAppear {
            guard !initialized else { return }; initialized = true
            guard let existing else { return }
            date = existing.date; dateWasSet = true; place = store.city(for: existing)?.place
            title = existing.title; story = existing.story; kept = store.photos(for: existing).map(\.id); photoOrder = kept; cover = existing.coverID
        }
        .onChange(of: selections) { _, items in importPhotos(items) }
        .onDisappear { importTask?.cancel(); if !saving { store.files.clearSession(session) } }
    }
    private func photoURL(_ id: UUID) -> URL? {
        drafts.first { $0.id == id }?.previewURL ?? store.photos.first { $0.id == id }.map { store.files.url($0.thumbnailPath) }
    }
    private func move(_ id: UUID, offset: Int) {
        guard let index = photoOrder.firstIndex(of: id), photoOrder.indices.contains(index + offset) else { return }
        photoOrder.swapAt(index, index + offset)
    }

    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty, !importing else { return }
        importing = true
        let fileStore = store.files, sessionID = session
        importTask = Task { @MainActor in
            defer { importing = false; selections = [] }
            for (index, item) in items.prefix(capacity).enumerated() {
                do {
                    try Task.checkCancellation(); progress = "正在导入第 \(index + 1) / \(items.count) 张"
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw MemoryFailure.invalidImage }
                    let draft = try await Task.detached(priority: .userInitiated) { try fileStore.stage(data, session: sessionID) }.value
                    if Task.isCancelled { fileStore.clearSession(sessionID); return }
                    drafts.append(draft); photoOrder.append(draft.id); if cover == nil { cover = draft.id }
                    if !dateWasSet, let suggested = draft.date { date = suggested; dateWasSet = true }
                } catch is CancellationError { return }
                catch { self.error = error.localizedDescription; return }
            }
        }
    }
    private func save() {
        guard let place else { return }
        focusedField = nil
        saving = true; progress = "正在保存回忆…"
        Task { @MainActor in
            do {
                let result = try await store.save(existing: existing, place: place, date: date, title: title, story: story, kept: kept, added: drafts, cover: cover, order: photoOrder)
                store.files.clearSession(session); saving = false
                HapticFeedback.tap(); onSave(result); dismiss()
            } catch { saving = false; self.error = error.localizedDescription }
        }
    }
}
