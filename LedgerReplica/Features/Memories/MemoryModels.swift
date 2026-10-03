import Foundation
import SwiftData

@Model final class MemoryCity {
    @Attribute(.unique) var key: String
    var country: String
    var countryCode: String
    var province: String
    var name: String
    var latitude: Double
    var longitude: Double
    init(_ place: MemoryPlace) {
        key = place.id; country = place.country; countryCode = place.countryCode
        province = place.province; name = place.name; latitude = place.latitude; longitude = place.longitude
    }
    var place: MemoryPlace { MemoryPlace(id: key, country: country, countryCode: countryCode, province: province, name: name, latitude: latitude, longitude: longitude) }
}

@Model final class MemoryEntry {
    @Attribute(.unique) var id: UUID
    var cityKey: String
    var date: Date
    var title: String
    var story: String
    var coverID: UUID
    var createdAt: Date
    var updatedAt: Date
    init(id: UUID, cityKey: String, date: Date, title: String, story: String, coverID: UUID) {
        self.id = id; self.cityKey = cityKey; self.date = date; self.title = title
        self.story = story; self.coverID = coverID; createdAt = Date(); updatedAt = Date()
    }
}

@Model final class MemoryPhoto {
    @Attribute(.unique) var id: UUID
    var memoryID: UUID
    var originalPath: String
    var previewPath: String
    var thumbnailPath: String
    var order: Int
    var width: Int
    var height: Int
    init(_ draft: MemoryDraftPhoto, memoryID: UUID, order: Int, prefix: String) {
        id = draft.id; self.memoryID = memoryID; self.order = order
        originalPath = prefix + "/original"; previewPath = prefix + "/preview.jpg"
        thumbnailPath = prefix + "/thumbnail.jpg"; width = draft.width; height = draft.height
    }
}

enum MemorySchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [MemoryCity.self, MemoryEntry.self, MemoryPhoto.self] }
}
enum MemoryMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [MemorySchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

struct MemoryPlace: Identifiable, Hashable, Sendable {
    let id: String
    let country: String
    let countryCode: String
    let province: String
    let name: String
    let latitude: Double
    let longitude: Double
    var fullName: String {
        let parts = countryCode == "CN" ? [province, name] : [country, province, name]
        var seen = Set<String>()
        return parts.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: " · ")
    }
    static func key(countryCode: String, province: String, city: String) -> String {
        [countryCode, province, city].map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "|")
    }
    static let hangzhou = MemoryPlace(id: "CN|浙江省|杭州市", country: "中国", countryCode: "CN", province: "浙江省", name: "杭州市", latitude: 30.2741, longitude: 120.1551)
    static let paris = MemoryPlace(id: "FR|Île-de-France|Paris", country: "法国", countryCode: "FR", province: "Île-de-France", name: "Paris", latitude: 48.8566, longitude: 2.3522)
}

struct MemoryDraftPhoto: Identifiable, Sendable {
    let id: UUID
    let directory: URL
    let width: Int
    let height: Int
    let date: Date?
    var previewURL: URL { directory.appendingPathComponent("thumbnail.jpg") }
}

enum MemoryFailure: LocalizedError {
    case invalidImage, missingPhoto, storage, missingCity
    var errorDescription: String? {
        switch self {
        case .invalidImage: return "这张照片无法读取，请重新选择。"
        case .missingPhoto: return "请至少保留一张照片。"
        case .storage: return "照片保存失败，请检查可用空间后重试。已填写的内容会保留。"
        case .missingCity: return "请选择已确认的城市。"
        }
    }
}
