#if DEBUG
import UIKit

/// Physical-device QA uses its own directory. Neither the financial store nor
/// the user's Memories directory is reset or seeded by these flags.
@MainActor enum MemoryDeviceFixtures {
    private static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MemoriesDeviceQA", isDirectory: true)
    }
    static func cleanIfRequested() {
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-device-qa-cleanup") {
            try? FileManager.default.removeItem(at: root)
        }
    }
    static func open() async throws -> MemoryStore {
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-device-qa-reset") {
            try? FileManager.default.removeItem(at: root)
        }
        let store = try MemoryStore(root: root)
        var directory = root
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        if !store.entries.isEmpty {
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-device-qa-append"),
               let entry = store.entries.max(by: { store.photos(for: $0).count < store.photos(for: $1).count }),
               let city = store.city(for: entry) {
                let session = UUID()
                defer { store.files.clearSession(session) }
                let drafts = try await stagePhotos(files: store.files, session: session, count: 1, startingAt: store.photos.count)
                try await store.save(existing: entry, place: city.place, date: entry.date, title: entry.title, story: entry.story, kept: store.photos(for: entry).map(\.id), added: drafts, cover: entry.coverID)
            }
            return store
        }
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-atlas-qa") {
            let places: [MemoryPlace] = [
                .hangzhou,
                MemoryPlace(id: "qa-shanghai", country: "中国", countryCode: "CN", province: "上海市", name: "上海市", latitude: 31.2305, longitude: 121.4737),
                MemoryPlace(id: "qa-huangshan", country: "中国", countryCode: "CN", province: "安徽省", name: "黄山市", latitude: 29.936, longitude: 117.9371),
                MemoryPlace(id: "qa-nanchang", country: "中国", countryCode: "CN", province: "江西省", name: "南昌市", latitude: 28.683, longitude: 115.858),
                MemoryPlace(id: "qa-changsha", country: "中国", countryCode: "CN", province: "湖南省", name: "长沙市", latitude: 28.2283, longitude: 112.9389),
                MemoryPlace(id: "qa-zhuhai", country: "中国", countryCode: "CN", province: "广东省", name: "珠海市", latitude: 22.2716, longitude: 113.5769),
                MemoryPlace(id: "qa-shenzhen", country: "中国", countryCode: "CN", province: "广东省", name: "深圳市", latitude: 22.5435, longitude: 114.0579),
                MemoryPlace(id: "qa-huizhou", country: "中国", countryCode: "CN", province: "广东省", name: "惠州市", latitude: 23.1124, longitude: 114.4156),
                MemoryPlace(id: "qa-sanya", country: "中国", countryCode: "CN", province: "海南省", name: "三亚市", latitude: 18.2351, longitude: 109.5413)
            ]
            let session = UUID()
            defer { store.files.clearSession(session) }
            let photos = try await stagePhotos(files: store.files, session: session, count: places.count)
            for (index, place) in places.enumerated() {
                try await store.save(existing: nil, place: place, date: Date(timeIntervalSince1970: 1_759_276_800 - Double(index) * 86400), title: "", story: "地图浏览测试", kept: [], added: [photos[index]], cover: photos[index].id)
            }
            return store
        }
        let session = UUID()
        defer { store.files.clearSession(session) }
        let drafts = try await stagePhotos(files: store.files, session: session, count: 33)
        let date = Date(timeIntervalSince1970: 1_759_276_800)
        try await store.save(existing: nil, place: .hangzhou, date: date, title: "真机测试 · 杭州30张", story: "独立测试库，33张合成12MP照片，不包含私人相册。", kept: [], added: Array(drafts.prefix(30)), cover: drafts[0].id)
        try await store.save(existing: nil, place: .hangzhou, date: date.addingTimeInterval(-86400), title: "真机测试 · 再访杭州", story: "同城多段回忆", kept: [], added: [drafts[30]], cover: drafts[30].id)
        try await store.save(existing: nil, place: .paris, date: date.addingTimeInterval(-172800), title: "真机测试 · 巴黎", story: "海外自动定位", kept: [], added: Array(drafts.suffix(2)), cover: drafts[31].id)
        return store
    }
    // Every image is released before creating the next one; avoid retaining
    // an entire 12MP album in the import pipeline.
    private static func stagePhotos(files: MemoryPhotoFiles, session: UUID, count: Int, startingAt: Int = 0) async throws -> [MemoryDraftPhoto] {
        try await Task.detached(priority: .userInitiated) {
            try (startingAt..<(startingAt + count)).map { index in
                try autoreleasepool {
                    let format = UIGraphicsImageRendererFormat(); format.scale = 1
                    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4032, height: 3024), format: format)
                    let data = renderer.jpegData(withCompressionQuality: 0.9) { context in
                        UIColor(hue: CGFloat(index % 33) / 33, saturation: 0.35, brightness: 0.75, alpha: 1).setFill()
                        context.fill(CGRect(x: 0, y: 0, width: 4032, height: 3024))
                        for column in 0..<40 {
                            UIColor(white: CGFloat((column + index) % 10) / 12, alpha: 0.25).setFill()
                            context.fill(CGRect(x: column * 101, y: 0, width: 50, height: 3024))
                        }
                        NSString(string: "MEMORY QA  \(index + 1)").draw(at: CGPoint(x: 240, y: 1350), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 160), .foregroundColor: UIColor.white])
                    }
                    return try files.stage(data, session: session)
                }
            }
        }.value
    }
}
#endif
