import SwiftUI

struct MemoriesRootView: View {
    let isActive: Bool
    @State private var store: MemoryStore?
    @State private var failure: String?
    var body: some View {
        Group {
            if let store { MemoriesView(store: store, isActive: isActive).modelContainer(store.container) }
            else {
                ZStack {
                    AppTheme.memorySpace.ignoresSafeArea()
                    if let failure {
                        ContentUnavailableView { Label("回忆暂时无法打开", systemImage: "externaldrive.badge.exclamationmark") } description: { Text(failure) } actions: { Button("重试") { Task { await load() } } }
                    } else { ProgressView("正在打开我们的星球…") }
                }.environment(\.colorScheme, .dark)
            }
        }.task(id: isActive) { if isActive, store == nil { await load() } }
    }
    private func load() async {
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-reset") {
                let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Memories")
                try? FileManager.default.removeItem(at: directory)
            }
            #endif
            let loaded: MemoryStore
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-device-qa") {
                loaded = try await MemoryDeviceFixtures.open()
            } else {
                MemoryDeviceFixtures.cleanIfRequested()
                loaded = try MemoryStore()
            }
            #else
            loaded = try MemoryStore()
            #endif
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-missing-preview"), let photo = loaded.photos.first {
                try? FileManager.default.removeItem(at: loaded.files.url(photo.previewPath))
            }
            #endif
            store = loaded; failure = nil
        } catch { failure = error.localizedDescription }
    }
}

private enum MemoryRoute: Identifiable {
    case add, cities, city(String), detail(UUID)
    var id: String {
        switch self {
        case .add: return "add"
        case .cities: return "cities"
        case .city(let id): return "city" + id
        case .detail(let id): return "detail" + id.uuidString
        }
    }
}

struct MemoriesView: View {
    let store: MemoryStore
    let isActive: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var globeCamera = MemoryGlobeCamera()
    @State private var route: MemoryRoute?
    @State private var pausedForDetail = false
    @State private var selectedCity: String?
    @State private var showsGlobe = false
    @State private var mapCommand = MemoryMapCommand()
    private var cityKeys: [String] { store.usedCities.map(\.key) }
    private var renderActive: Bool { isActive && scenePhase == .active && !pausedForDetail }
    var body: some View {
        GeometryReader { geometry in
            let globeHeight = max(260, min(geometry.size.height * 0.40, 420))
            ZStack {
                AppTheme.memorySpace.ignoresSafeArea()
                MemoryStars().ignoresSafeArea().allowsHitTesting(false)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        header.padding(.horizontal, 22).padding(.top, 8)
                        mapSwitcher.padding(.horizontal, 22)
                        ZStack {
                            // Keep MapKit's renderer alive across mode changes. Tearing it
                            // down during tile loading can crash VectorKit on iOS 18.
                            atlas(height: globeHeight).opacity(showsGlobe ? 0 : 1)
                                .allowsHitTesting(!showsGlobe).accessibilityHidden(showsGlobe)
                            if showsGlobe { globe(height: globeHeight) }
                        }
                        if let city = store.usedCities.first(where: { $0.key == selectedCity }) {
                            cityPreview(city).padding(.horizontal, 22)
                        }
                        recent.padding(.bottom, 76)
                    }
                }
            }
        }
        .onChange(of: cityKeys) { _, keys in
            if let selectedCity, !keys.contains(selectedCity) { self.selectedCity = nil }
            mapCommand = MemoryMapCommand()
        }
        .environment(\.colorScheme, .dark)
        .sheet(item: $route, onDismiss: { pausedForDetail = false }) { destination in
            switch destination {
            case .add:
                MemoryEditor(store: store) { entry in focus(entry.cityKey) }
            case .cities:
                MemoryBrowserSheet(store: store, initialCityKey: nil, keys: nil, onFocus: focus, onDetailVisibility: { pausedForDetail = $0 })
            case .city(let key):
                MemoryBrowserSheet(store: store, initialCityKey: key, keys: nil, onFocus: focus, onDetailVisibility: { pausedForDetail = $0 })
            case .detail(let id):
                NavigationStack { MemoryDetailView(store: store, id: id, onSaved: focus) }.onAppear { pausedForDetail = true }
            }
        }
        .tint(AppTheme.memoryGold)
    }
    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("把日子，收藏成星光").font(.system(size: 12, weight: .medium)).tracking(2).foregroundStyle(AppTheme.memoryMuted)
                Text("我们的星球").font(.system(size: 27, weight: .bold)).foregroundStyle(.white).accessibilityIdentifier("memory_home_title")
                Text("\(store.usedCities.count) 座城市 · \(store.entries.count) 段回忆").font(.system(size: 14)).foregroundStyle(AppTheme.memoryMuted).accessibilityIdentifier("memory_summary")
            }
            Spacer()
            Button { route = .add } label: { Image(systemName: "plus").font(.system(size: 23, weight: .light)).frame(width: 46, height: 46).background(.white.opacity(0.09), in: Circle()).overlay(Circle().stroke(.white.opacity(0.14))) }
                .foregroundStyle(.white).accessibilityLabel("添加回忆").accessibilityIdentifier("memory_add")
        }
    }
    private func globe(height: CGFloat) -> some View {
        MemoryGlobePanel(cities: store.usedCities, camera: globeCamera, height: height, selectedCity: selectedCity, renderActive: renderActive, beaconsActive: renderActive && route == nil && showsGlobe, selectCity: selectCity, fitFootprints: { showsGlobe = false; fitFootprints() })
    }
    private var recent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("最近的回忆").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                Spacer()
                Button { route = .cities } label: { HStack(spacing: 5) { Text("全部城市"); Image(systemName: "chevron.right").font(.caption) }.font(.system(size: 13)).foregroundStyle(AppTheme.memoryMuted) }.accessibilityIdentifier("memory_all_cities")
            }.padding(.horizontal, 22)
            if store.entries.isEmpty {
                Button { route = .add } label: {
                    VStack(spacing: 9) {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 27)).foregroundStyle(AppTheme.memoryGold)
                        Text("从一张照片，开始我们的故事").font(.system(size: 16, weight: .medium)).foregroundStyle(.white)
                        Text("把一起走过的地方，收藏在星球上").font(.system(size: 12)).foregroundStyle(AppTheme.memoryMuted)
                    }.frame(maxWidth: .infinity).padding(.vertical, 26).background(AppTheme.memoryPanel.opacity(0.85), in: RoundedRectangle(cornerRadius: AppTheme.cardRadius))
                }.padding(.horizontal, 22).accessibilityIdentifier("memory_empty_add")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(store.entries.prefix(20)), id: \.id) { entry in
                            Button { focus(entry.cityKey); route = .detail(entry.id) } label: { MemoryCard(store: store, entry: entry).frame(width: 295, height: 192) }
                                .accessibilityLabel(entry.title).accessibilityIdentifier("memory_card_\(entry.title)")
                        }
                    }.padding(.horizontal, 22)
                }
            }
            Text("地球影像：NASA / Blue Marble").font(.system(size: 9)).foregroundStyle(AppTheme.memoryMuted.opacity(0.6)).padding(.horizontal, 22)
        }
    }
    private func updatePose(_ value: MemoryGlobePose) {
        if reduceMotion { globeCamera.pose = value } else { withAnimation(.easeInOut(duration: 0.45)) { globeCamera.pose = value } }
    }
    private func focus(_ key: String) {
        guard let city = store.cities.first(where: { $0.key == key }) else { return }
        selectedCity = key
        mapCommand = MemoryMapCommand(action: .focus(city.place))
        updatePose(MemoryGlobePose(latitude: city.latitude, longitude: city.longitude, zoom: max(1.18, globeCamera.pose.zoom)))
    }
    private func selectCity(_ key: String) {
        selectedCity = key
    }
    private func fitFootprints() {
        updatePose(.china)
        selectedCity = nil
        mapCommand = MemoryMapCommand()
    }
    private var mapSwitcher: some View {
        HStack(spacing: 4) {
            Button { showsGlobe = false; fitFootprints() } label: { Label("城市地图", systemImage: "map").padding(.horizontal, 12).frame(height: 36).background(showsGlobe ? Color.clear : AppTheme.memoryPanel, in: Capsule()) }
                .accessibilityIdentifier("memory_mode_map")
            Button { showsGlobe = true } label: { Label("星球总览", systemImage: "globe.asia.australia").padding(.horizontal, 12).frame(height: 36).background(showsGlobe ? AppTheme.memoryPanel : Color.clear, in: Capsule()) }
                .accessibilityIdentifier("memory_mode_globe")
            Spacer(minLength: 0)
        }.font(.system(size: 13, weight: .medium)).foregroundStyle(AppTheme.memoryGold)
    }
    private func atlas(height: CGFloat) -> some View {
        MemoryAtlasPanel(cities: store.usedCities, height: height, selectedCity: selectedCity, visible: !showsGlobe && renderActive, beaconsActive: renderActive && route == nil && !showsGlobe, mapCommand: $mapCommand, selectCity: selectCity, fitFootprints: fitFootprints)
    }
    private func cityPreview(_ city: MemoryCity) -> some View {
        let entry = store.entries.first { $0.cityKey == city.key }
        return HStack(spacing: 4) {
            Button { route = .city(city.key) } label: {
                HStack(spacing: 12) {
                    MemoryPhotoView(url: entry.flatMap { store.cover(for: $0) }.map { store.files.url($0.thumbnailPath) }, edge: 200)
                        .frame(width: 62, height: 68).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(MemoryCityLabel.name(city)).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                        if let entry { Text(entry.date.formatted(.dateTime.year().month().day())).font(.system(size: 12)).foregroundStyle(AppTheme.memoryMuted) }
                        Text("查看回忆").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppTheme.memoryGold)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppTheme.memoryGold)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("查看\(city.name)的回忆").accessibilityIdentifier("memory_preview_open")
            Button { selectedCity = nil } label: { Image(systemName: "xmark").font(.system(size: 12)).frame(width: 44, height: 44).foregroundStyle(AppTheme.memoryMuted) }
                .accessibilityLabel("收起城市预览").accessibilityIdentifier("memory_preview_close")
        }.padding(12).background(AppTheme.memoryPanel, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius))
    }
}

private struct MemoryStars: View {
    var body: some View {
        Canvas { context, size in
            for i in 0..<95 {
                let x = CGFloat((i * 167 + 29) % 997) / 997 * size.width
                let y = CGFloat((i * 293 + 83) % 991) / 991 * size.height
                let radius: CGFloat = i % 9 == 0 ? 1 : 0.5
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(i % 9 == 0 ? 0.5 : 0.15)))
            }
        }
    }
}

struct MemoryCard: View {
    let store: MemoryStore
    let entry: MemoryEntry
    private var dateText: String { entry.date.formatted(.dateTime.year().month().day()) }
    private var defaultTitle: String { "\(store.city(for: entry)?.name ?? "") · \(dateText)" }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MemoryPhotoView(url: store.cover(for: entry).map { store.files.url($0.thumbnailPath) }, edge: 700)
            LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title == defaultTitle ? (store.city(for: entry).map(MemoryCityLabel.name) ?? entry.title) : entry.title).font(.system(size: 17, weight: .semibold)).lineLimit(1).foregroundStyle(.white)
                HStack {
                    Text(entry.title == defaultTitle ? dateText : "\(store.city(for: entry).map(MemoryCityLabel.name) ?? "") · \(dateText)").lineLimit(1)
                    Spacer(minLength: 3)
                    Label("\(store.photos(for: entry).count)", systemImage: "photo.stack").fixedSize()
                }.font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
            }.padding(14)
        }.clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius))
    }
}

struct MemoryCityPanel: View {
    let store: MemoryStore
    let cityKey: String
    let onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    private var city: MemoryCity? { store.cities.first { $0.key == cityKey } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(city?.place.fullName ?? "城市回忆").font(.title2.bold())
                Text("\(store.entries.filter { $0.cityKey == cityKey }.count) 段回忆 · \(city.map { store.count(for: $0) } ?? 0) 张照片").font(.subheadline).foregroundStyle(AppTheme.memoryMuted).accessibilityIdentifier("memory_city_summary")
                ForEach(store.entries.filter { $0.cityKey == cityKey }, id: \.id) { entry in
                    NavigationLink(value: MemoryDestination.detail(entry.id)) { MemoryCard(store: store, entry: entry).frame(height: 190) }.accessibilityIdentifier("memory_city_entry_\(entry.title)")
                }
                if !store.entries.contains(where: { $0.cityKey == cityKey }) { ContentUnavailableView("这里还没有回忆", systemImage: "photo") }
            }.padding(22)
        }.background(AppTheme.memorySpace).preferredColorScheme(.dark).tint(AppTheme.memoryGold)
        .navigationTitle(city?.name ?? "城市回忆").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
    }
}

private enum MemoryDestination: Hashable {
    case city(String)
    case detail(UUID)
}

/// Owns the navigation path independently from the globe's camera and rendering updates.
struct MemoryBrowserSheet: View {
    let store: MemoryStore
    let initialCityKey: String?
    let keys: [String]?
    let onFocus: (String) -> Void
    let onDetailVisibility: (Bool) -> Void
    @State private var path: [MemoryDestination] = []
    @State private var detent: PresentationDetent = .large
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let initialCityKey { MemoryCityPanel(store: store, cityKey: initialCityKey, onSaved: onFocus) }
                else {
                    List {
                        ForEach(store.usedCities.filter { keys == nil || keys!.contains($0.key) }, id: \.key) { city in
                            NavigationLink(value: MemoryDestination.city(city.key)) {
                                HStack(spacing: 12) {
                                    Image(systemName: "mappin.circle.fill").font(.title2).foregroundStyle(AppTheme.memoryGold)
                                    VStack(alignment: .leading, spacing: 5) { Text(city.name); Text(city.place.fullName).font(.caption).foregroundStyle(.secondary) }
                                    Spacer(); Text("\(store.count(for: city)) 张").font(.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, 7)
                            }.accessibilityIdentifier("memory_list_\(city.countryCode)_\(city.name)")
                        }
                        if store.usedCities.isEmpty { Text("添加回忆后，城市会出现在这里。").foregroundStyle(.secondary) }
                    }
                    .navigationTitle(keys == nil ? "一起走过的城市" : "选择城市").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
                }
            }
            .navigationDestination(for: MemoryDestination.self) { destination in
                switch destination {
                case .city(let key): MemoryCityPanel(store: store, cityKey: key, onSaved: onFocus)
                case .detail(let id): MemoryDetailView(store: store, id: id, onSaved: onFocus)
                }
            }
        }
        .preferredColorScheme(.dark).tint(AppTheme.memoryGold)
        .presentationDetents([.medium, .large], selection: $detent).presentationDragIndicator(.visible)
        .onAppear { if initialCityKey != nil { detent = .medium } }
        .onChange(of: path) { _, destinations in
            if case .detail = destinations.last { detent = .large; onDetailVisibility(true) }
            else {
                onDetailVisibility(false)
                if case .city(let key) = destinations.last { onFocus(key) }
            }
        }
    }
}

private enum MemoryDeletion { case whole, photo }

struct MemoryDetailView: View {
    let store: MemoryStore
    let id: UUID
    let onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected = 0
    @State private var editing = false
    @State private var fullscreen = false
    @State private var deletion: MemoryDeletion?
    @State private var error: String?
    private var entry: MemoryEntry? { store.entries.first { $0.id == id } }
    private var deletionTitle: String {
        if deletion == .whole { return "删除这段回忆及所有照片？" }
        if let entry, store.photos(for: entry).count == 1 { return "这是最后一张照片，删除后整段回忆也会移除。" }
        return "删除当前照片？"
    }
    var body: some View {
        Group {
            if let entry {
                let photos = store.photos(for: entry)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        TabView(selection: $selected) {
                            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                                Button { fullscreen = true } label: { MemoryPhotoView(url: store.files.url(photo.previewPath), edge: 2048).frame(height: 390) }.tag(index).accessibilityIdentifier("memory_detail_photo_\(index)")
                            }
                        }.tabViewStyle(.page(indexDisplayMode: .never)).frame(height: 390).accessibilityIdentifier("memory_photo_pager")
                        VStack(alignment: .leading, spacing: 14) {
                            Text("\(min(selected + 1, photos.count)) / \(photos.count)").font(.caption).foregroundStyle(AppTheme.memoryMuted).accessibilityIdentifier("memory_detail_count")
                            HStack(alignment: .top) {
                                Text(entry.title).font(.title2.bold()).accessibilityIdentifier("memory_detail_title")
                                Spacer()
                                Menu {
                                    Button("编辑回忆") { editing = true }
                                    Button("删除当前照片", role: .destructive) { deletion = .photo }
                                    Button("删除整段回忆", role: .destructive) { deletion = .whole }
                                } label: { Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44) }
                                .accessibilityIdentifier("memory_detail_menu")
                            }
                            Label(entry.date.formatted(.dateTime.year().month().day()), systemImage: "calendar").font(.subheadline).foregroundStyle(AppTheme.memoryMuted)
                            Label(store.city(for: entry)?.place.fullName ?? "", systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(AppTheme.memoryMuted)
                            if !entry.story.isEmpty { Text(entry.story).font(.body).lineSpacing(6) }
                            Button("编辑回忆") { editing = true }.accessibilityIdentifier("memory_edit")
                        }.padding(.horizontal, 22).padding(.bottom, 30)
                    }
                }.background(AppTheme.memorySpace)
                .sheet(isPresented: $editing) { MemoryEditor(store: store, existing: entry) { result in selected = 0; onSaved(result.cityKey) } }
                .fullScreenCover(isPresented: $fullscreen) {
                    ZStack(alignment: .topTrailing) {
                        Color.black.ignoresSafeArea()
                        if photos.indices.contains(selected) { MemoryZoomPhoto(url: store.files.url(photos[selected].originalPath)).ignoresSafeArea() }
                        Button { fullscreen = false } label: { Image(systemName: "xmark").font(.title3).padding(14).background(.ultraThinMaterial, in: Circle()) }.padding(20).accessibilityLabel("关闭照片")
                    }.preferredColorScheme(.dark)
                }

            } else { ContentUnavailableView("回忆已移除", systemImage: "photo") }
        }
        .preferredColorScheme(.dark).tint(AppTheme.memoryGold).navigationTitle("回忆详情").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        .confirmationDialog(deletionTitle, isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), titleVisibility: .visible) {
            if deletion == .whole {
                Button("删除整段回忆", role: .destructive) {
                    guard let entry else { return }
                    do { try store.delete(entry); dismiss() } catch { self.error = error.localizedDescription }
                }
            } else {
                Button("删除照片", role: .destructive) {
                    guard let entry else { return }
                    let photos = store.photos(for: entry)
                    guard photos.indices.contains(selected) else { return }
                    do {
                        try store.deletePhoto(photos[selected], from: entry)
                        selected = max(0, min(selected, photos.count - 2))
                        if photos.count == 1 { dismiss() }
                    } catch { self.error = error.localizedDescription }
                }
            }
        }
        .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("好") { error = nil } } message: { Text(error ?? "") }
    }
}

@Observable final class MemoryGlobeCamera {
    var pose = MemoryGlobePose.china
}

private struct MemoryGlobePanel: View {
    let cities: [MemoryCity]
    let camera: MemoryGlobeCamera
    let height: CGFloat
    let selectedCity: String?
    let renderActive: Bool
    let beaconsActive: Bool
    let selectCity: (String) -> Void
    let fitFootprints: () -> Void
    @State private var dragStart: MemoryGlobePose?
    @State private var zoomStart: Double?
    @State private var earthReady = false
    @State private var earthRevision = 0
    @State private var earthError: String?
    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                ZStack {
                    // A soft halo behind the rendered sphere; geographic content is always the 3D mesh.
                    Circle().fill(AppTheme.memoryGlow.opacity(0.18)).blur(radius: 25).padding(24)
                    if renderActive { MemoryEarthView(pose: camera.pose, onFailure: { earthError = $0 }, onReady: { earthReady = true }).id(earthRevision) }
                    if let earthError {
                        VStack { Text(earthError).font(.footnote); Button("重试") { self.earthError = nil; earthRevision += 1 } }.padding().background(AppTheme.memoryPanel, in: RoundedRectangle(cornerRadius: 12))
                    }
                    MemoryCityMarkers(cities: cities, points: cities.compactMap { city in
                        camera.pose.projected(latitude: city.latitude, longitude: city.longitude, size: geometry.size).map { MemoryMapPoint(id: city.key, point: $0) }
                    }, size: geometry.size, selected: selectedCity, active: beaconsActive, globe: true, onSelect: selectCity)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 12).onChanged { value in
                    if dragStart == nil { dragStart = camera.pose }
                    guard let start = dragStart else { return }
                    camera.pose.longitude = (start.longitude - value.translation.width * 0.3 / camera.pose.zoom).truncatingRemainder(dividingBy: 360)
                    camera.pose.latitude = min(80, max(-80, start.latitude + value.translation.height * 0.25 / camera.pose.zoom))
                }.onEnded { _ in dragStart = nil })
                .simultaneousGesture(MagnificationGesture().onChanged { value in
                    if zoomStart == nil { zoomStart = camera.pose.zoom }
                    camera.pose.zoom = min(1.85, max(0.7, (zoomStart ?? 1.18) * value))
                }.onEnded { _ in zoomStart = nil })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("memory_globe")
                .accessibilityValue(camera.pose.accessibilityValue + (earthReady ? " 已加载" : " 加载中"))
            }.frame(height: height).clipped()
            HStack {
                Text("拖动星球 · 点击城市看回忆").font(.system(size: 11)).foregroundStyle(AppTheme.memoryMuted)
                Spacer()
                Button { fitFootprints() } label: { Label("全部足迹", systemImage: "scope").font(.system(size: 13)).frame(height: 44) }
                    .accessibilityIdentifier("memory_fit_footprints")
            }.padding(.horizontal, 22)
        }
    }
}

private struct MemoryAtlasPanel: View {
    let cities: [MemoryCity]
    let height: CGFloat
    let selectedCity: String?
    let visible: Bool
    let beaconsActive: Bool
    @Binding var mapCommand: MemoryMapCommand
    let selectCity: (String) -> Void
    let fitFootprints: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mapPoints: [MemoryMapPoint] = []
    @State private var mapViewport = ""
    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geometry in
                ZStack {
                    MemoryAtlas(places: cities.map(\.place), command: mapCommand, animated: !reduceMotion, visible: visible, points: $mapPoints, viewport: $mapViewport)
                    MemoryCityMarkers(cities: cities, points: mapPoints, size: geometry.size, selected: selectedCity, active: beaconsActive, onSelect: selectCity)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("memory_atlas")
                .accessibilityValue(mapViewport)
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 8) {
                        Button { mapCommand = MemoryMapCommand(action: .zoom(0.5)) } label: { Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44) }
                            .accessibilityLabel("放大地图").accessibilityIdentifier("memory_map_zoom_in")
                        Button { mapCommand = MemoryMapCommand(action: .zoom(2)) } label: { Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44) }
                            .accessibilityLabel("缩小地图").accessibilityIdentifier("memory_map_zoom_out")
                        Button(action: fitFootprints) { Label("全部足迹", systemImage: "scope").padding(.horizontal, 12).frame(height: 44) }
                            .accessibilityIdentifier("memory_fit_footprints")
                    }.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .background(AppTheme.memoryPanel.opacity(0.96), in: Capsule()).padding(10)
                }
            }.frame(height: height).clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius))
                .padding(.horizontal, 16)
            Text("点击城市看回忆 · 双指缩放探索").font(.system(size: 11)).foregroundStyle(AppTheme.memoryMuted)
        }
    }
}
