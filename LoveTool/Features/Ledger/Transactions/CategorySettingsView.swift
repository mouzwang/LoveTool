import SwiftData
import SwiftUI

struct CategorySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(TransactionCatalog.self) private var catalog
    @Query private var ledgers: [Ledger]
    @Query private var categories: [LedgerCategory]
    @State private var kind: EntryKind
    @State private var addsRoot = false
    @State private var message: String?

    let ledgerID: UUID?

    init(kind: EntryKind, ledgerID: UUID?) {
        self.ledgerID = ledgerID
        _kind = State(initialValue: kind)
        _categories = Query(filter: #Predicate<LedgerCategory> { $0.ledger?.id == ledgerID }, sort: \.sortOrder)
    }

    private var ledger: Ledger? { ledgers.first { $0.id == ledgerID } }

    private var roots: [LedgerCategory] {
        categories.filter {
            $0.kind == kind && $0.sourceLevel == 0 && !$0.isArchived
        }
    }

    var body: some View {
        let childCounts = categories.reduce(into: [String: Int]()) { counts, category in
            guard !category.isArchived, let parentID = category.parentSourceIdentifier else { return }
            counts[parentID, default: 0] += 1
        }
        return NavigationStack {
            List {
                Picker("收支类型", selection: $kind) {
                    Text("支出").tag(EntryKind.expense)
                    Text("收入").tag(EntryKind.income)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("category-settings-kind")

                Section {
                    ForEach(roots) { root in
                        NavigationLink {
                            CategoryGroupView(parent: root)
                        } label: {
                            let count = root.sourceIdentifier.flatMap { childCounts[$0] } ?? 0
                            CategoryManagementLabel(category: root, children: count)
                        }
                        .accessibilityIdentifier("category-manage-\(root.name)")
                        .swipeActions {
                            Button("停用", role: .destructive) { archive(root) }
                        }
                    }
                    .onMove(perform: move)
                } footer: {
                    if roots.isEmpty { Text("该账本还没有这个类型的分类。") }
                }

                Section {
                    Button("补全默认分类", action: supplement)
                        .disabled(ledger == nil)
                        .accessibilityIdentifier("category-supplement")
                }
            }
            .navigationTitle("分类设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("category-settings-done")
                }
                ToolbarItem(placement: .bottomBar) {
                    Button { addsRoot = true } label: { Label("新增分类", systemImage: "plus.circle.fill") }
                        .disabled(ledger == nil)
                        .accessibilityIdentifier("category-add-root")
                }
            }
            .sheet(isPresented: $addsRoot) {
                if let ledger { CategoryEditSheet(category: nil, kind: kind, ledger: ledger) }
            }
            .alert("分类设置", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("好") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
        .tint(AppTheme.blue)
    }

    private func supplement() {
        guard let ledger else { return }
        do {
            let count = try LedgerCategorySeeder.supplement(for: ledger, in: context)
            refresh()
            message = count == 0 ? "默认分类已齐全。" : "已新增 \(count) 个分类。"
        } catch { message = error.localizedDescription }
    }

    private func archive(_ category: LedgerCategory) {
        category.isArchived = true
        save([category])
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        var sorted = roots
        sorted.move(fromOffsets: offsets, toOffset: destination)
        let changed = sorted.enumerated().compactMap { index, category -> LedgerCategory? in
            guard category.sortOrder != index else { return nil }
            category.sortOrder = index
            return category
        }
        save(changed)
    }

    private func save(_ categories: [LedgerCategory]) {
        do {
            try ChangeJournal.saveCategories(categories, in: context)
            refresh()
        } catch { message = error.localizedDescription }
    }

    private func refresh() {
        catalog.refresh(from: context)
        Task { await GlobalSearchEngine.shared.invalidate() }
    }
}

private struct CategoryGroupView: View {
    @Query(sort: \LedgerCategory.sortOrder) private var children: [LedgerCategory]
    @State private var editing: LedgerCategory?
    @State private var addsChild = false
    let parent: LedgerCategory

    init(parent: LedgerCategory) {
        self.parent = parent
        let sourceID = parent.sourceIdentifier
        let ledgerID = parent.ledger?.id
        let raw = parent.kindRaw
        _children = Query(filter: #Predicate<LedgerCategory> {
            $0.ledger?.id == ledgerID && $0.parentSourceIdentifier == sourceID && $0.sourceLevel == 1 && $0.kindRaw == raw
        }, sort: \.sortOrder)
    }

    var body: some View {
        List {
            Section("一级分类") {
                Button { editing = parent } label: {
                    CategoryManagementLabel(category: parent)
                }
                .accessibilityIdentifier("category-edit-root")
            }
            Section("二级分类") {
                ForEach(children.filter { !$0.isArchived }) { child in
                    Button { editing = child } label: {
                        CategoryManagementLabel(category: child)
                    }
                    .accessibilityIdentifier("category-edit-\(child.name)")
                }
                Button { addsChild = true } label: { Label("新增二级分类", systemImage: "plus.circle") }
                    .disabled(parent.sourceIdentifier == nil || parent.ledger == nil)
                    .accessibilityIdentifier("category-add-child")
            }
        }
        .navigationTitle(parent.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { category in
            CategoryEditSheet(category: category, kind: category.kind, ledger: category.ledger)
        }
        .sheet(isPresented: $addsChild) {
            CategoryEditSheet(category: nil, kind: parent.kind, ledger: parent.ledger, parent: parent)
        }
    }
}

private struct CategoryManagementLabel: View {
    let category: LedgerCategory
    var children = 0

    var body: some View {
        let icon = CategorySymbolResolver.icon(
            for: category.name, parentName: nil, sourceIdentifier: category.sourceIdentifier,
            storedSymbol: category.systemSymbol, kind: category.kind
        )
        HStack(spacing: 12) {
            CategoryIconView(assetName: icon.assetName, systemSymbol: icon.systemSymbol)
                .font(.system(size: 18))
                .frame(width: 22, height: 22)
                .foregroundStyle(.primary)
                .frame(width: 38, height: 38)
                .background(AppTheme.canvas, in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(category.name).foregroundStyle(.primary)
                if children > 0 {
                    Text("\(children) 个二级分类").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(icon.assetName.flatMap(CategoryIconCatalog.name(for:)) ?? "系统图标")
    }
}

private struct CategoryEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(TransactionCatalog.self) private var catalog
    let category: LedgerCategory?
    let kind: EntryKind
    let ledger: Ledger?
    let parent: LedgerCategory?
    @State private var name: String
    @State private var symbol: String
    @State private var error: String?

    init(category: LedgerCategory?, kind: EntryKind, ledger: Ledger?, parent: LedgerCategory? = nil) {
        self.category = category
        self.kind = kind
        self.ledger = ledger
        self.parent = parent
        _name = State(initialValue: category?.name ?? "")
        _symbol = State(initialValue: category?.systemSymbol ?? "asset:\(CategorySymbolResolver.importFallback(for: kind))")
    }

    private var icon: CategoryIcon {
        CategorySymbolResolver.icon(for: name, parentName: parent?.name, sourceIdentifier: category?.sourceIdentifier,
                                   storedSymbol: symbol, kind: kind)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("分类名称", text: $name)
                        .accessibilityIdentifier("category-name")
                    NavigationLink {
                        CategoryIconPicker(selectedKey: icon.assetName) { key in
                            symbol = "asset:\(key)"
                        }
                    } label: {
                        HStack {
                            Text("分类图标")
                            Spacer()
                            CategoryIconView(assetName: icon.assetName, systemSymbol: icon.systemSymbol)
                                .font(.system(size: 22))
                                .frame(width: 26, height: 26)
                                .foregroundStyle(.primary)
                        }
                    }
                    .accessibilityIdentifier("category-open-icons")
                }
                if let error { Text(error).foregroundStyle(AppTheme.destructive) }
            }
            .navigationTitle(category == nil ? (parent == nil ? "新增分类" : "新增二级分类") : "编辑分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(CategorySymbolResolver.clean(name).isEmpty)
                        .accessibilityIdentifier("category-save")
                }
            }
        }
    }

    private func save() {
        let name = CategorySymbolResolver.clean(name)
        guard !name.isEmpty, let ledger else { return }
        let model: LedgerCategory
        if let category {
            model = category
            model.name = name
            model.systemSymbol = symbol
        } else {
            let parentID = parent?.sourceIdentifier
            if parent != nil && parentID == nil { return }
            model = LedgerCategory(
                sourceIdentifier: UUID().uuidString, parentSourceIdentifier: parentID,
                sourceLevel: parent == nil ? 0 : 1, name: name, kind: kind, systemSymbol: symbol,
                colorHex: parent?.colorHex ?? LedgerCategorySeeder.color(for: kind), sortOrder: Int.max, ledger: ledger
            )
            context.insert(model)
        }
        do {
            try ChangeJournal.saveCategories([model], in: context)
            catalog.refresh(from: context)
            Task { await GlobalSearchEngine.shared.invalidate() }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct CategoryIconPicker: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var group: String?
    @State private var selected: String?
    let onSelect: (String) -> Void

    init(selectedKey: String?, onSelect: @escaping (String) -> Void) {
        let canonical = selectedKey.map(CategoryIconCatalog.canonicalKey(for:))
        _selected = State(initialValue: canonical)
        _group = State(initialValue: CategoryIconCatalog.groups.first { $0.items.contains { $0.id == canonical } }?.id)
        self.onSelect = onSelect
    }

    private var searchActive: Bool { !CategorySymbolResolver.clean(query).isEmpty }

    private var items: [CategoryIconCatalog.Item] {
        if searchActive { return CategoryIconCatalog.results(for: query) }
        guard let group else { return CategoryIconCatalog.results(for: "") }
        return CategoryIconCatalog.groups.first { $0.id == group }?.items ?? []
    }

    var body: some View {
        VStack(spacing: 12) {
            if let selected {
                let name = CategoryIconCatalog.name(for: selected)
                HStack(spacing: 14) {
                    CategoryIconView(assetName: selected, systemSymbol: "tag")
                        .frame(width: 36, height: 36)
                        .foregroundStyle(AppTheme.blue)
                        .frame(width: 56, height: 56)
                        .background(AppTheme.blue.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已选图标").font(.caption).foregroundStyle(AppTheme.secondaryText)
                        Text(name ?? "分类图标").font(.headline)
                    }
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.blue)
                }
                .padding(12)
                .background {
                    RoundedRectangle(cornerRadius: 16).fill(.white)
                        .shadow(color: .black.opacity(0.045), radius: 4, y: 2)
                }
                .padding(.horizontal, 16)
                .accessibilityIdentifier("category-icon-preview")
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.secondaryText)
                TextField("搜索图标", text: $query)
                    .focused($searchFocused)
                    .accessibilityIdentifier("category-icon-search")
                    .textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("清除搜索")
                }
            }
            .padding(12)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 16)

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    groupButton("全部", key: nil)
                    ForEach(CategoryIconCatalog.groups) { group in groupButton(group.id, key: group.id) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("category-icon-groups")

            if items.isEmpty {
                ContentUnavailableView("没有找到图标", systemImage: "magnifyingglass")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 8)], spacing: 8) {
                        ForEach(items) { item in
                            Button {
                                selected = item.id
                                searchFocused = false
                            } label: { iconCell(item) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(item.name)
                                .accessibilityAddTraits(selected == item.id ? [.isSelected] : [])
                                .accessibilityIdentifier("category-choose-\(item.id)")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .padding(.top, 8)
        .background(AppTheme.canvas)
        .navigationTitle("选图标")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    guard let selected else { return }
                    onSelect(selected)
                    dismiss()
                }
                .disabled(selected == nil)
                .accessibilityIdentifier("category-icon-done")
            }
        }
    }

    private func groupButton(_ title: String, key: String?) -> some View {
        let active = !searchActive && group == key
        return Button {
            query = ""
            group = key
        } label: {
            Text(title).font(.subheadline.weight(active ? .semibold : .regular))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(.primary)
                .background(active ? AppTheme.blue.opacity(0.10) : .white, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .accessibilityIdentifier("category-group-\(title)")
    }

    private func iconCell(_ item: CategoryIconCatalog.Item) -> some View {
        let active = selected == item.id
        let shape = RoundedRectangle(cornerRadius: 12)
        return VStack(spacing: 7) {
            CategoryIconView(assetName: item.id, systemSymbol: "tag")
                .frame(width: 27, height: 27)
                .accessibilityHidden(true)
            Text(item.name)
                .font(.caption2.weight(active ? .semibold : .regular))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .frame(height: 78)
        .background {
            shape.fill(active ? Color(hex: "EAF3FF") : .white)
                .shadow(color: .black.opacity(active ? 0.07 : 0.025), radius: 3, y: 2)
        }
        .overlay(shape.strokeBorder(active ? AppTheme.blue.opacity(0.75) : Color.primary.opacity(0.11),
                                    lineWidth: 1 / displayScale))
        .overlay(alignment: .topTrailing) {
            if active {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.blue)
                    .padding(5)
                    .accessibilityHidden(true)
            }
        }
    }
}
