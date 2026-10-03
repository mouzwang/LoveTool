import SwiftData
import SwiftUI
import CoreLocation

@MainActor @Observable final class MemoryStore {
    let container: ModelContainer
    let files: MemoryPhotoFiles
    private let context: ModelContext
    private(set) var cities: [MemoryCity] = []
    private(set) var entries: [MemoryEntry] = []
    private(set) var photos: [MemoryPhoto] = []
    private var photosByMemory: [UUID: [MemoryPhoto]] = [:]
    private var entriesByCity: [String: [MemoryEntry]] = [:]
    private var photoCountsByCity: [String: Int] = [:]
    var errorMessage: String?

    init(root: URL? = nil, inMemory: Bool = false) throws {
        let directory = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Memories", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        files = MemoryPhotoFiles(root: directory)
        let schema = Schema(versionedSchema: MemorySchemaV1.self)
        let configuration = inMemory ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true) : ModelConfiguration("Memories", schema: schema, url: directory.appendingPathComponent("memories.store"), cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, migrationPlan: MemoryMigrationPlan.self, configurations: configuration)
        context = container.mainContext; context.autosaveEnabled = false
        try reload()
        try files.recover(keeping: Set(photos.map(\.id)))
    }
    func reload() throws {
        cities = try context.fetch(FetchDescriptor<MemoryCity>())
        entries = try context.fetch(FetchDescriptor<MemoryEntry>(sortBy: [SortDescriptor(\.date, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]))
        photos = try context.fetch(FetchDescriptor<MemoryPhoto>(sortBy: [SortDescriptor(\.order)]))
        photosByMemory = Dictionary(grouping: photos, by: \.memoryID)
        entriesByCity = Dictionary(grouping: entries, by: \.cityKey)
        photoCountsByCity = entriesByCity.mapValues { group in group.reduce(0) { $0 + (photosByMemory[$1.id]?.count ?? 0) } }
    }
    var usedCities: [MemoryCity] { cities.filter { entriesByCity[$0.key] != nil }.sorted { $0.name < $1.name } }
    func city(for entry: MemoryEntry) -> MemoryCity? { cities.first { $0.key == entry.cityKey } }
    func photos(for entry: MemoryEntry) -> [MemoryPhoto] { photosByMemory[entry.id] ?? [] }
    func cover(for entry: MemoryEntry) -> MemoryPhoto? { photos(for: entry).first { $0.id == entry.coverID } ?? photos(for: entry).first }
    func count(for city: MemoryCity) -> Int { photoCountsByCity[city.key] ?? 0 }

    @discardableResult
    func save(existing: MemoryEntry?, place: MemoryPlace, date: Date, title: String, story: String, kept: [UUID], added: [MemoryDraftPhoto], cover: UUID?, order: [UUID]? = nil) async throws -> MemoryEntry {
        guard !kept.isEmpty || !added.isEmpty else { throw MemoryFailure.missingPhoto }
        guard !place.name.isEmpty, (-90...90).contains(place.latitude), (-180...180).contains(place.longitude) else { throw MemoryFailure.missingCity }
        var cityKey = place.id
        if !cities.contains(where: { $0.key == cityKey }) {
            let coordinate = CLLocation(latitude: place.latitude, longitude: place.longitude)
            let nearby = cities.filter { $0.countryCode == place.countryCode && coordinate.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < 35_000 }
            if !nearby.isEmpty, let identity = await MemoryCityCatalog.shared.identity(for: place) {
                for city in nearby {
                    if await MemoryCityCatalog.shared.identity(for: city.place) == identity { cityKey = city.key; break }
                }
            }
        }
        let memoryID = existing?.id ?? UUID()
        let photoIDs = kept + added.map(\.id)
        let orderedIDs = order ?? photoIDs
        guard Set(orderedIDs).count == orderedIDs.count, Set(orderedIDs) == Set(photoIDs),
              kept.allSatisfy({ id in photos.contains { $0.id == id && $0.memoryID == memoryID } }) else { throw MemoryFailure.missingPhoto }
        let fileStore = files
        // Copy rather than move so the editor remains retryable after a storage/database failure.
        let copied = try await Task.detached(priority: .userInitiated) { () throws -> [UUID] in
            var committed: [UUID] = []
            do {
                for draft in added {
                    let destination = fileStore.url("Photos/\(draft.id)")
                    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    guard !FileManager.default.fileExists(atPath: destination.path) else { throw MemoryFailure.storage }
                    committed.append(draft.id)
                    try FileManager.default.copyItem(at: draft.directory, to: destination)
                }
                return committed
            } catch {
                for id in committed { fileStore.removePhoto(id) }
                throw MemoryFailure.storage
            }
        }.value
        let removed = existing.map { entry in photos(for: entry).filter { !kept.contains($0.id) } } ?? []
        let removedIDs = removed.map(\.id)
        var didCommit = false
        do {
            if !cities.contains(where: { $0.key == cityKey }) { context.insert(MemoryCity(place)) }
            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let defaultTitle = "\(place.name) · \(date.formatted(.dateTime.year().month().day()))"
            let entry = existing ?? MemoryEntry(id: memoryID, cityKey: cityKey, date: date, title: defaultTitle, story: story, coverID: orderedIDs[0])
            if existing == nil { context.insert(entry) }
            entry.cityKey = cityKey; entry.date = date; entry.title = cleanTitle.isEmpty ? defaultTitle : cleanTitle
            entry.story = story; entry.updatedAt = Date(); entry.coverID = cover.flatMap { orderedIDs.contains($0) ? $0 : nil } ?? orderedIDs[0]
            for id in kept { photos.first { $0.id == id }?.order = orderedIDs.firstIndex(of: id)! }
            for draft in added { context.insert(MemoryPhoto(draft, memoryID: memoryID, order: orderedIDs.firstIndex(of: draft.id)!, prefix: "Photos/\(draft.id)")) }
            for photo in removed { context.delete(photo) }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-save-failure") { throw MemoryFailure.storage }
            #endif
            try context.save()
            didCommit = true
            for id in removedIDs { files.removePhoto(id) }
            try reload()
            return entry
        } catch {
            if !didCommit {
                context.rollback()
                for id in copied { files.removePhoto(id) }
            }
            try? reload()
            throw error
        }
    }
    func delete(_ entry: MemoryEntry) throws {
        let removed = photos(for: entry)
        let removedIDs = removed.map(\.id)
        do {
            for photo in removed { context.delete(photo) }
            context.delete(entry)
            try context.save()
        } catch { context.rollback(); throw error }
        for id in removedIDs { files.removePhoto(id) }
        try reload()
    }
    func deletePhoto(_ photo: MemoryPhoto, from entry: MemoryEntry) throws {
        guard photo.memoryID == entry.id else { throw MemoryFailure.missingPhoto }
        let photoID = photo.id
        let remaining = photos(for: entry).filter { $0.id != photo.id }
        if remaining.isEmpty { try delete(entry); return }
        do {
            if entry.coverID == photo.id { entry.coverID = remaining[0].id }
            context.delete(photo); entry.updatedAt = Date()
            try context.save()
        } catch { context.rollback(); throw error }
        files.removePhoto(photoID); try reload()
    }
}
