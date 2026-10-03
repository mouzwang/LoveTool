import XCTest
import UIKit
import SwiftData
@testable import LedgerReplica

@MainActor final class MemoryTests: XCTestCase {
    private var root: URL!
    private var store: MemoryStore!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("MemoryTests-\(UUID())")
        store = try MemoryStore(root: root)
    }
    override func tearDownWithError() throws { store = nil; try? FileManager.default.removeItem(at: root) }
    private func photo() throws -> MemoryDraftPhoto {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 60))
        let data = renderer.jpegData(withCompressionQuality: 0.9) { context in
            UIColor.systemTeal.setFill(); context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        }
        return try store.files.stage(data, session: UUID())
    }
    private func save(place: MemoryPlace = .hangzhou, added: [MemoryDraftPhoto]) async throws -> MemoryEntry {
        try await store.save(existing: nil, place: place, date: Date(timeIntervalSince1970: 1000), title: "旅行", story: "故事", kept: [], added: added, cover: added.first?.id)
    }
    func testGlobalCatalogDisambiguatesCountryAndRejectsShopQueries() async throws {
        let paris = await MemoryCityCatalog.shared.search("法国巴黎")
        XCTAssertEqual(paris.first?.countryCode, "FR")
        XCTAssertEqual(paris.first?.name, "Paris")
        XCTAssertEqual(try XCTUnwrap(paris.first?.latitude), 48.853, accuracy: 0.05)
        let saoPaulo = await MemoryCityCatalog.shared.search("São Paulo")
        XCTAssertEqual(saoPaulo.first?.countryCode, "BR")
        let invalid = await MemoryCityCatalog.shared.search("法国巴黎金丽阁店")
        XCTAssertTrue(invalid.isEmpty)
        let london = await MemoryCityCatalog.shared.search("United Kingdom London")
        XCTAssertEqual(london.first?.countryCode, "GB")
    }
    func testReopeningStoreThenAppendingWithCachedCityAndDefaultTitle() async throws {
        for index in 0..<12 {
            store = nil
            store = try MemoryStore(root: root)
            let cachedPlace = store.cities.first?.place ?? .hangzhou
            let draft = try photo()
            let entry = try await store.save(existing: nil, place: cachedPlace, date: Date(timeIntervalSince1970: Double(index)), title: "", story: "", kept: [], added: [draft], cover: draft.id)
            XCTAssertTrue(entry.title.contains(cachedPlace.name))
            XCTAssertEqual(store.usedCities.count, 1)
            XCTAssertEqual(store.entries.count, index + 1)
        }
    }
    func testAlternateLanguageCityNamesReuseExistingCity() async throws {
        _ = try await save(added: [photo()])
        let english = MemoryPlace(id: "CN|Zhejiang|Hangzhou", country: "China", countryCode: "CN", province: "Zhejiang", name: "Hangzhou", latitude: 30.2936, longitude: 120.1614)
        _ = try await save(place: english, added: [photo()])
        XCTAssertEqual(store.cities.count, 1)
        XCTAssertEqual(store.usedCities.count, 1)
        XCTAssertEqual(Set(store.entries.map(\.cityKey)).count, 1)
        store = nil; store = try MemoryStore(root: root)
        XCTAssertEqual(store.count(for: store.usedCities[0]), 2)
    }
    func testMultipleMemoriesReuseCityAndPersistOriginalsAfterStagingRemoved() async throws {
        let first = try photo(), second = try photo()
        let entry = try await save(added: [first, second])
        _ = try await save(added: [photo()])
        XCTAssertEqual(store.usedCities.count, 1); XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.count(for: store.usedCities[0]), 3)
        try FileManager.default.removeItem(at: root.appendingPathComponent("Staging"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.files.url(store.photos(for: entry)[0].originalPath).path))
        store = nil
        store = try MemoryStore(root: root)
        XCTAssertEqual(store.entries.count, 2); XCTAssertEqual(store.photos.count, 3)
        XCTAssertEqual(store.entries[0].story, "故事")
    }
    func testEditingCityRemovesOldMarkerAndPreservesFiles() async throws {
        let entry = try await save(added: [photo()])
        let ids = store.photos(for: entry).map(\.id)
        _ = try await store.save(existing: entry, place: .paris, date: entry.date, title: "巴黎", story: "", kept: ids, added: [], cover: ids.first)
        XCTAssertEqual(store.usedCities.map(\.countryCode), ["FR"])
        XCTAssertEqual(store.cities.count, 2, "Old city remains cached for offline reuse")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.files.url(store.photos[0].originalPath).path))
    }
    func testDeleteCoverSelectsNextAndDeleteLastRemovesMemory() async throws {
        let entry = try await save(added: [photo(), photo()])
        let first = store.photos(for: entry)[0]
        try store.deletePhoto(first, from: entry)
        XCTAssertEqual(store.photos.count, 1); XCTAssertEqual(entry.coverID, store.photos[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.files.url(first.originalPath).path))
        try store.deletePhoto(store.photos[0], from: entry)
        XCTAssertTrue(store.entries.isEmpty); XCTAssertTrue(store.usedCities.isEmpty)
        XCTAssertEqual(store.cities.count, 1)
    }
    func testMissingSourceRollsBackAllCopiedPhotosAndPreservesEditorDraft() async throws {
        let first = try photo()
        let missing = MemoryDraftPhoto(id: UUID(), directory: root.appendingPathComponent("missing"), width: 10, height: 10, date: nil)
        do { _ = try await save(added: [first, missing]); XCTFail("Should fail") } catch { }
        XCTAssertTrue(store.entries.isEmpty); XCTAssertTrue(store.photos.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.previewURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.files.url("Photos/\(first.id)").path))
        _ = try await save(added: [first]); XCTAssertEqual(store.entries.count, 1)
    }
    func testRecoveryRemovesUnreferencedFilesAndStagingOnly() async throws {
        let entry = try await save(added: [photo()])
        let entryID = entry.id
        let orphan = UUID()
        try FileManager.default.createDirectory(at: store.files.url("Photos/\(orphan)"), withIntermediateDirectories: true)
        store = nil; store = try MemoryStore(root: root)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.files.url("Photos/\(orphan)").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.files.url("Staging").path))
        XCTAssertEqual(store.entries[0].id, entryID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.files.url(store.photos[0].originalPath).path))
    }
    func testInvalidImageAndUnwritableDestinationProduceNoRecords() throws {
        XCTAssertThrowsError(try store.files.stage(Data("invalid".utf8), session: UUID()))
        let blocker = root.appendingPathComponent("blocker"); try Data().write(to: blocker)
        let blockedFiles = MemoryPhotoFiles(root: blocker)
        let data = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).jpegData(withCompressionQuality: 1) { _ in }
        XCTAssertThrowsError(try blockedFiles.stage(data, session: UUID()))
        XCTAssertTrue(store.entries.isEmpty)
    }
    func testEmptyPhotosRejectedAndOriginalOrderPreserved() async throws {
        do { _ = try await save(added: []); XCTFail("Must require a photo") } catch { }
        let a = try photo(), b = try photo()
        let entry = try await save(added: [a, b])
        _ = try await store.save(existing: entry, place: .hangzhou, date: entry.date, title: "", story: "", kept: [b.id, a.id], added: [], cover: b.id)
        XCTAssertEqual(store.photos(for: entry).map(\.id), [b.id, a.id]); XCTAssertEqual(entry.coverID, b.id)
        XCTAssertFalse(entry.title.isEmpty)
    }
    func testChinaProjectionHidesBackAndRemainsSphericalThroughZoom() {
        let size = CGSize(width: 428, height: 410)
        let pose = MemoryGlobePose.china
        XCTAssertNotNil(pose.projected(latitude: 30.2741, longitude: 120.1551, size: size))
        XCTAssertNotNil(pose.projected(latitude: 43.8, longitude: 87.6, size: size))
        XCTAssertNil(pose.projected(latitude: 40, longitude: -74, size: size))
        let center = pose.projected(latitude: 34, longitude: 105, size: size)!
        XCTAssertEqual(center.x, size.width / 2, accuracy: 0.01); XCTAssertEqual(center.y, size.height / 2, accuracy: 0.01)
        XCTAssertGreaterThan(pose.distance(size: size), 1)
        var zoom = pose; zoom.zoom = 1.85
        XCTAssertLessThan(zoom.distance(size: size), pose.distance(size: size)); XCTAssertGreaterThan(zoom.distance(size: size), 1)
    }
    func testDenseCityLabelsKeepEveryCityWithSeparateHitTargets() {
        let cities = [MemoryCity(.hangzhou), MemoryCity(.paris)]
        let points = cities.map { MemoryMapPoint(id: $0.key, point: CGPoint(x: 210, y: 180)) }
        let labels = MemoryCityLabelLayout.labels(cities: cities, points: points, size: CGSize(width: 396, height: 360), selected: nil)
        XCTAssertEqual(labels.count, 2)
        XCTAssertFalse(labels[0].frame.intersects(labels[1].frame))
        XCTAssertTrue(labels.allSatisfy { $0.frame.height >= 44 })
    }
    func testCityLabelsRetainOffsetsAcrossSixHundredCameraFramesAndOcclusion() {
        let cities = [MemoryCity(.hangzhou), MemoryCity(.paris)]
        let points = cities.enumerated().map { MemoryMapPoint(id: $0.element.key, point: CGPoint(x: 170 + $0.offset * 25, y: 150)) }
        let cache = MemoryCityLabelCache()
        let size = CGSize(width: 396, height: 360)
        let original = cache.labels(cities: cities, points: points, size: size, selected: nil, globe: false, revision: nil)
        for frame in 0..<600 {
            let delta = CGFloat(frame % 40)
            let moved = points.map { MemoryMapPoint(id: $0.id, point: CGPoint(x: $0.point.x + delta, y: $0.point.y - delta)) }
            let labels = cache.labels(cities: cities, points: moved, size: size, selected: cities[0].key, globe: false, revision: nil)
            for (before, after) in zip(original, labels) {
                XCTAssertEqual(after.frame.midX - before.frame.midX, delta, accuracy: 0.001)
                XCTAssertEqual(after.frame.midY - before.frame.midY, -delta, accuracy: 0.001)
            }
        }
        _ = cache.labels(cities: cities, points: [], size: size, selected: nil, globe: false, revision: nil)
        let returned = cache.labels(cities: cities, points: points, size: size, selected: nil, globe: false, revision: nil)
        XCTAssertEqual(returned.map(\.frame), original.map(\.frame))
        XCTAssertEqual(cache.layoutPasses, 1, "Camera movement must never run collision searches")
    }
    func testBeaconStopsOffscreenResumesAndRemovesDeletedCities() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        let view = MemoryBeaconView(frame: window.bounds)
        window.addSubview(view)
        let points = [MemoryMapPoint(id: "city", point: CGPoint(x: 100, y: 100))]
        view.update(points: points, selected: nil, active: true)
        let glow = try XCTUnwrap(view.layer.sublayers?.first?.sublayers?.first)
        XCTAssertNotNil(glow.animation(forKey: "breathing"))
        view.removeFromSuperview()
        XCTAssertNil(glow.animation(forKey: "breathing"))
        window.addSubview(view)
        XCTAssertNotNil(glow.animation(forKey: "breathing"))
        view.update(points: points, selected: nil, active: false)
        XCTAssertNil(glow.animation(forKey: "breathing"))
        view.update(points: [], selected: nil, active: true)
        XCTAssertTrue(view.layer.sublayers?.isEmpty ?? true)
        view.stop()
    }
    func testAtlasFitHandlesSingleCityEmptyStoreAndDateLine() {
        XCTAssertEqual(MemoryAtlas.fittedRegion([]).center.longitude, 105)
        XCTAssertEqual(MemoryAtlas.fittedRegion([.paris]).center.longitude, MemoryPlace.paris.longitude, accuracy: 0.001)
        let places = [-179.0, 179.0].map { longitude in
            MemoryPlace(id: "\(longitude)", country: "", countryCode: "", province: "", name: "", latitude: 10, longitude: longitude)
        }
        let region = MemoryAtlas.fittedRegion(places)
        XCTAssertEqual(abs(region.center.longitude), 180, accuracy: 0.001)
        XCTAssertLessThan(region.span.longitudeDelta, 4)
    }
    func testNewPhotoCanMoveAheadOfExistingAndCoverPersists() async throws {
        let a = try photo(), b = try photo()
        let entry = try await save(added: [a])
        _ = try await store.save(existing: entry, place: .hangzhou, date: entry.date, title: entry.title, story: "", kept: [a.id], added: [b], cover: b.id, order: [b.id, a.id])
        XCTAssertEqual(store.photos(for: entry).map(\.id), [b.id, a.id])
        XCTAssertEqual(store.cover(for: entry)?.id, b.id)
        XCTAssertEqual(store.count(for: store.usedCities[0]), 2)
        store = nil; store = try MemoryStore(root: root)
        XCTAssertEqual(store.photos(for: store.entries[0]).map(\.id), [b.id, a.id])
    }

}
