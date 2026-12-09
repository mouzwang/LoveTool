import SwiftUI
import MapKit

@MainActor @Observable final class MemoryCitySearch {
    var query = ""
    var results: [MemoryPlace] = []
    var searching = false
    var error: String?
    private var search: MKLocalSearch?
    private let geocoder = CLGeocoder()
    private var requestID = UUID()
    func cancel() { requestID = UUID(); search?.cancel(); geocoder.cancelGeocode(); searching = false }
    func run() async {
        cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { results = []; return }
        let id = UUID(); requestID = id; searching = true; error = nil
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-search-offline") {
            error = "暂时无法搜索城市，请重试或选择已使用城市。"; searching = false; results = []; return
        }
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-search") {
            let englishHangzhou = MemoryPlace(id: "CN|Zhejiang|Hangzhou", country: "China", countryCode: "CN", province: "Zhejiang", name: "Hangzhou", latitude: 30.2936, longitude: 120.1614)
            results = [MemoryPlace.hangzhou, .paris, englishHangzhou, MemoryPlace(id: "CN|浙江省|绍兴市", country: "中国", countryCode: "CN", province: "浙江省", name: "绍兴市", latitude: 30, longitude: 120.5)].filter { $0.fullName.localizedCaseInsensitiveContains(text) || (text == "巴黎" && $0.countryCode == "FR") }
            searching = false; return
        }
        #endif
        let request = MKLocalSearch.Request(); request.naturalLanguageQuery = text; request.resultTypes = .address
        let active = MKLocalSearch(request: request); search = active
        do {
            let response = try await active.start()
            guard requestID == id else { return }
            results = Self.places(response.mapItems.map(\.placemark))
            if results.isEmpty { await fallback(text, id: id) }
        } catch {
            guard requestID == id else { return }
            await fallback(text, id: id)
        }
        if requestID == id { searching = false }
    }
    private func fallback(_ text: String, id: UUID) async {
        let catalog = await MemoryCityCatalog.shared.search(text)
        guard requestID == id else { return }
        if !catalog.isEmpty { results = catalog; error = nil; return }
        do {
            let placemarks = try await geocoder.geocodeAddressString(text, in: nil, preferredLocale: Locale(identifier: "zh_Hans_CN"))
            guard requestID == id else { return }
            results = Self.places(placemarks.filter { $0.thoroughfare == nil })
            error = results.isEmpty ? "没有找到城市，请补充国家或省份名称后重试。" : nil
        } catch {
            guard requestID == id else { return }
            results = []; self.error = "暂时无法搜索城市，请重试或选择已使用城市。"
        }
    }
    private static func places(_ placemarks: [CLPlacemark]) -> [MemoryPlace] {
        var unique = Set<String>()
        return placemarks.compactMap { p in
            guard let name = p.locality ?? p.subAdministrativeArea, !name.isEmpty,
                  let code = p.isoCountryCode, let coordinate = p.location?.coordinate else { return nil }
            let province = p.administrativeArea ?? ""
            let key = MemoryPlace.key(countryCode: code, province: province, city: name)
            guard unique.insert(key).inserted else { return nil }
            return MemoryPlace(id: key, country: p.country ?? code, countryCode: code, province: province, name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
        }
    }
}

struct MemoryCityPicker: View {
    let store: MemoryStore
    let onSelect: (MemoryPlace) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = MemoryCitySearch()
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索全球城市", text: $search.query)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                            .accessibilityIdentifier("memory_city_search")
                            .onSubmit { Task { await search.run() } }
                        if !search.query.isEmpty {
                            Button { search.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.borderless).accessibilityLabel("清除城市搜索")
                        }
                    }
                }
                if !store.cities.isEmpty {
                    Section("已使用城市 · 可离线选择") {
                        ForEach(store.cities.filter { search.query.isEmpty || $0.place.fullName.localizedCaseInsensitiveContains(search.query) }.sorted { $0.name < $1.name }, id: \.key) { city in row(city.place) }
                    }
                }
                Section {
                    if search.searching { ProgressView("正在搜索…") }
                    ForEach(search.results) { row($0) }
                    if let error = search.error {
                        Text(error).foregroundStyle(.secondary)
                        Button("重新搜索") { Task { await search.run() } }.accessibilityIdentifier("memory_city_retry")
                    } else if search.query.isEmpty { Text("输入城市名，例如浙江杭州、Paris。请选择城市所在的国家和省份。").foregroundStyle(.secondary) }
                } header: { Text("全球城市") } footer: {
                    Text("城市坐标后备资料：GeoNames · CC BY 4.0；涵盖主要城市及行政首府。")
                }
            }
            .task(id: search.query) {
                search.cancel()
                do { try await Task.sleep(for: .milliseconds(450)); try Task.checkCancellation(); await search.run() } catch { }
            }
            .onDisappear { search.cancel() }
            .navigationTitle("选择城市").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
        .preferredColorScheme(.dark).tint(AppTheme.memoryGold)
    }
    private func row(_ place: MemoryPlace) -> some View {
        Button { onSelect(place); dismiss() } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(place.name).foregroundStyle(.primary)
                Text(place.fullName).font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 5)
        }.accessibilityIdentifier("memory_city_\(place.countryCode)_\(place.name)")
    }
}
