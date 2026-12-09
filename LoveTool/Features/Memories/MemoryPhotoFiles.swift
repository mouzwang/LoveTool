import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Only files referenced by committed metadata survive recovery. Staging never contains user-visible records.
struct MemoryPhotoFiles: Sendable {
    let root: URL
    init(root: URL) { self.root = root }
    func url(_ path: String) -> URL { root.appendingPathComponent(path) }
    func stage(_ data: Data, session: UUID) throws -> MemoryDraftPhoto {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { throw MemoryFailure.invalidImage }
        let id = UUID()
        let directory = root.appendingPathComponent("Staging/\(session)/\(id)")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("original"), options: .atomic)
            try writeThumbnail(source, edge: 2048, to: directory.appendingPathComponent("preview.jpg"))
            try writeThumbnail(source, edge: 480, to: directory.appendingPathComponent("thumbnail.jpg"))
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            let date = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap { formatter.date(from: $0) }
            return MemoryDraftPhoto(id: id, directory: directory, width: width, height: height, date: date)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
    private func writeThumbnail(_ source: CGImageSource, edge: Int, to url: URL) throws {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: edge]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw MemoryFailure.invalidImage }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw MemoryFailure.storage }
    }
    func clearSession(_ session: UUID) { try? FileManager.default.removeItem(at: url("Staging/\(session)")) }
    func removePhoto(_ id: UUID) { try? FileManager.default.removeItem(at: url("Photos/\(id)")) }
    func recover(keeping photoIDs: Set<UUID>) throws {
        try? FileManager.default.removeItem(at: url("Staging"))
        let directory = url("Photos")
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        for child in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            if let id = UUID(uuidString: child.lastPathComponent), !photoIDs.contains(id) { try FileManager.default.removeItem(at: child) }
        }
    }
}
