import SwiftUI
import MapKit

struct MemoryMapPoint: Equatable, Identifiable {
    let id: String
    let point: CGPoint
}

struct MemoryMapCommand {
    enum Action { case fit, focus(MemoryPlace), zoom(Double) }
    let id = UUID()
    var action: Action = .fit
}

/// A regional, native map keeps cities readable beyond the earth texture's resolution.
struct MemoryAtlas: UIViewRepresentable {
    let places: [MemoryPlace]
    let command: MemoryMapCommand
    let animated: Bool
    let visible: Bool
    @Binding var points: [MemoryMapPoint]
    @Binding var viewport: String
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> MKMapView {
        let map = AtlasMapView()
        map.delegate = context.coordinator
        let style = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        style.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = style
        map.overrideUserInterfaceStyle = .dark
        map.isRotateEnabled = false; map.isPitchEnabled = false
        map.showsCompass = false; map.showsScale = false
        map.onLayout = { [weak coordinator = context.coordinator] map in coordinator?.publish(map) }
        return map
    }
    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        map.isHidden = !visible
        if coordinator.commandID != command.id {
            coordinator.commandID = command.id
            switch command.action {
            case .fit:
                map.setRegion(Self.fittedRegion(places), animated: animated && coordinator.hasPresented)
            case .focus(let place):
                map.setCenter(CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), animated: animated)
            case .zoom(let factor):
                var region = map.region
                region.span.latitudeDelta = min(160, max(0.015, region.span.latitudeDelta * factor))
                region.span.longitudeDelta = min(350, max(0.015, region.span.longitudeDelta * factor))
                map.setRegion(region, animated: animated)
            }
            coordinator.hasPresented = true
        }
        if coordinator.places != places {
            coordinator.places = places
            coordinator.publish(map)
        }
    }
    static func fittedRegion(_ places: [MemoryPlace]) -> MKCoordinateRegion {
        guard !places.isEmpty else {
            return MKCoordinateRegion(center: .init(latitude: 34, longitude: 105), span: .init(latitudeDelta: 42, longitudeDelta: 48))
        }
        let latitudes = places.map(\.latitude)
        // Find the shortest longitude arc, including cities either side of the date line.
        let longitudes = places.map { ($0.longitude + 360).truncatingRemainder(dividingBy: 360) }.sorted()
        var largestGap = -Double.infinity, start = longitudes[0]
        for index in longitudes.indices {
            let next = index + 1 < longitudes.count ? longitudes[index + 1] : longitudes[0] + 360
            if next - longitudes[index] > largestGap {
                largestGap = next - longitudes[index]
                start = next.truncatingRemainder(dividingBy: 360)
            }
        }
        let arc = 360 - largestGap
        let centerLongitude = (start + arc / 2 + 180).truncatingRemainder(dividingBy: 360) - 180
        let low = latitudes.min()!, high = latitudes.max()!
        return MKCoordinateRegion(center: .init(latitude: min(80, max(-80, (low + high) / 2)), longitude: centerLongitude), span: .init(latitudeDelta: min(160, max(2, (high - low) * 1.65)), longitudeDelta: min(350, max(2.8, arc * 1.65))))
    }
    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: MemoryAtlas
        var commandID: UUID?
        var places: [MemoryPlace] = []
        var hasPresented = false
        var pending: DispatchWorkItem?
        init(_ parent: MemoryAtlas) { self.parent = parent }
        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) { publish(mapView) }
        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            publish(mapView)
            let value = String(format: "纬度%.2f 经度%.2f 范围%.2f", mapView.region.center.latitude, mapView.region.center.longitude, mapView.region.span.latitudeDelta)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.parent.viewport != value else { return }
                self.parent.viewport = value
            }
        }
        func publish(_ map: MKMapView) {
            guard parent.visible else { return }
            guard map.bounds.width > 0, map.bounds.height > 0 else { return }
            let points = parent.places.compactMap { place -> MemoryMapPoint? in
                let point = map.convert(CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), toPointTo: map)
                guard map.bounds.insetBy(dx: 12, dy: 18).contains(point) else { return nil }
                return MemoryMapPoint(id: place.id, point: point)
            }
            pending?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.parent.points != points { self.parent.points = points }
            }
            pending = work
            DispatchQueue.main.async(execute: work)
        }
    }
    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        coordinator.pending?.cancel(); map.delegate = nil
        (map as? AtlasMapView)?.onLayout = nil
    }
}
private final class AtlasMapView: MKMapView {
    var onLayout: ((MKMapView) -> Void)?
    override func layoutSubviews() { super.layoutSubviews(); onLayout?(self) }
}

struct MemoryCityLabel: Identifiable {
    let city: MemoryCity
    let point: CGPoint
    let frame: CGRect
    var id: String { city.key }
    var badge: CGRect { frame.insetBy(dx: 2, dy: 9) }
    var connectorEnd: CGPoint {
        CGPoint(x: min(max(point.x, badge.minX), badge.maxX), y: min(max(point.y, badge.minY), badge.maxY))
    }
    static func name(_ city: MemoryCity) -> String {
        city.countryCode == "CN" && city.name.hasSuffix("市") ? String(city.name.dropLast()) : city.name
    }
}

enum MemoryCityLabelLayout {
    /// Preserve independent 44pt targets, while letting the smaller visible badges sit close to their dots.
    static func labels(cities: [MemoryCity], points: [MemoryMapPoint], size: CGSize, selected: String?, bottomInset: CGFloat = 66) -> [MemoryCityLabel] {
        let positions = Dictionary(points.map { ($0.id, $0.point) }, uniquingKeysWith: { a, _ in a })
        let ordered = cities.sorted {
            let a = positions[$0.key]?.y ?? .greatestFiniteMagnitude
            let b = positions[$1.key]?.y ?? .greatestFiniteMagnitude
            return a == b ? $0.key < $1.key : a < b
        }
        var labels: [MemoryCityLabel] = []
        var candidates: [String: [CGRect]] = [:]
        for city in ordered {
            guard let point = positions[city.key] else { continue }
            let width = min(140, max(44, (MemoryCityLabel.name(city) as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: AppTheme.memoryLabelFontSize, weight: .medium)]).width + 20))
            var frames: [CGRect] = []
            let radii: [CGFloat] = [0, 10, 24, 44, 68, 100, 140]
            for radius in radii {
                for direction in 0..<8 {
                    let angle = Double(direction) * .pi / 4
                    let x = point.x + CGFloat(cos(angle)) * (width / 2 + 12 + radius)
                    let y = point.y + CGFloat(sin(angle)) * (32 + radius)
                    let center = CGPoint(x: x, y: y)
                    frames.append(CGRect(x: min(max(8, center.x - width / 2), max(8, size.width - width - 8)), y: min(max(6, center.y - 22), max(6, size.height - bottomInset - 44)), width: width, height: 44))
                }
            }
            candidates[city.key] = frames
            func score(_ frame: CGRect) -> CGFloat {
                let badge = frame.insetBy(dx: 2, dy: 9)
                let overlaps = labels.filter { $0.frame.insetBy(dx: -1, dy: -1).intersects(frame) }.count
                let covered = points.filter { badge.insetBy(dx: -7, dy: -7).contains($0.point) }.count
                return CGFloat(overlaps * 10000 + covered * 3000) + hypot(frame.midX - point.x, frame.midY - point.y)
            }
            let frame = frames.enumerated().min { a, b in
                let sa = score(a.element), sb = score(b.element)
                return sa == sb ? a.offset < b.offset : sa < sb
            }!.element
            labels.append(MemoryCityLabel(city: city, point: point, frame: frame))
        }
        // Revisit the greedy placements with all cities present, reducing long crossing leaders.
        for _ in 0..<3 {
            for index in labels.indices.reversed() {
                let label = labels[index]
                let others = labels.enumerated().filter { $0.offset != index }.map(\.element)
                func score(_ frame: CGRect) -> CGFloat {
                    let candidate = MemoryCityLabel(city: label.city, point: label.point, frame: frame)
                    let overlaps = others.filter { $0.frame.insetBy(dx: -1, dy: -1).intersects(frame) }.count
                    let covered = points.filter { candidate.badge.insetBy(dx: -7, dy: -7).contains($0.point) }.count
                    let crossings = others.filter { crosses(candidate.point, candidate.connectorEnd, $0.point, $0.connectorEnd) }.count
                    let throughLabels = others.filter { other in
                        let rect = other.badge.insetBy(dx: -2, dy: -2)
                        let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
                        return (0..<4).contains { crosses(candidate.point, candidate.connectorEnd, corners[$0], corners[($0 + 1) % 4]) }
                    }.count
                    return CGFloat(overlaps * 10000 + covered * 3000 + crossings * 300 + throughLabels * 1000) + hypot(candidate.connectorEnd.x - label.point.x, candidate.connectorEnd.y - label.point.y)
                }
                let frames = candidates[label.id] ?? [label.frame]
                let best = frames.min { score($0) < score($1) } ?? label.frame
                if score(best) < score(label.frame) {
                    labels[index] = MemoryCityLabel(city: label.city, point: label.point, frame: best)
                }
            }
        }
        return labels
    }
    private static func crosses(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0
    }
}

/// Cache the city-to-label offset, never the screen coordinate. Panning/rotation only translates
/// each label with its geographic point; offscreen cities retain their offset when they return.
final class MemoryCityLabelCache {
    private var offsets: [String: (CGSize, CGSize)] = [:]
    private var canvas = CGSize.zero
    private var revision: UUID?
    private(set) var layoutPasses = 0
    func labels(cities: [MemoryCity], points: [MemoryMapPoint], size: CGSize, selected: String?, globe: Bool, revision: UUID?) -> [MemoryCityLabel] {
        if canvas != size || self.revision != revision {
            offsets.removeAll(); canvas = size; self.revision = revision
        }
        let keys = Set(cities.map(\.key))
        offsets = offsets.filter { keys.contains($0.key) }
        if points.contains(where: { offsets[$0.id] == nil }) {
            layoutPasses += 1
            let initial = MemoryCityLabelLayout.labels(cities: cities, points: points, size: size, selected: selected, bottomInset: globe ? 8 : 66)
            for label in initial where offsets[label.id] == nil {
                offsets[label.id] = (CGSize(width: label.frame.midX - label.point.x, height: label.frame.midY - label.point.y), label.frame.size)
            }
        }
        let positions = Dictionary(points.map { ($0.id, $0.point) }, uniquingKeysWith: { a, _ in a })
        return cities.compactMap { city in
            guard let point = positions[city.key], let (offset, dimensions) = offsets[city.key] else { return nil }
            return MemoryCityLabel(city: city, point: point, frame: CGRect(x: point.x + offset.width - dimensions.width / 2, y: point.y + offset.height - dimensions.height / 2, width: dimensions.width, height: dimensions.height))
        }
    }
}

struct MemoryCityMarkers: View {
    let cities: [MemoryCity]
    let points: [MemoryMapPoint]
    let size: CGSize
    let selected: String?
    let active: Bool
    var globe = false
    var revision: UUID? = nil
    @State private var layoutCache = MemoryCityLabelCache()
    let onSelect: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var staticBeacons: Bool {
        #if DEBUG
        reduceMotion || ProcessInfo.processInfo.arguments.contains("-ui-testing-memory-reduce-motion")
        #else
        reduceMotion
        #endif
    }
    var body: some View {
        let labels = layoutCache.labels(cities: cities, points: points, size: size, selected: selected, globe: globe, revision: revision)
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for label in labels {
                    let end = label.connectorEnd
                    let distance = hypot(end.x - label.point.x, end.y - label.point.y)
                    guard distance > 8 else { continue }
                    let start = CGPoint(x: label.point.x + (end.x - label.point.x) * 6 / distance, y: label.point.y + (end.y - label.point.y) * 6 / distance)
                    var path = Path(); path.move(to: start); path.addLine(to: end)
                    let chosen = label.id == selected
                    context.stroke(path, with: .linearGradient(Gradient(colors: [AppTheme.memoryGold.opacity(chosen ? 0.8 : 0.45), AppTheme.memoryMuted.opacity(chosen ? 0.6 : 0.3)]), startPoint: start, endPoint: end), style: StrokeStyle(lineWidth: chosen ? 1 : 0.65, lineCap: .round))
                }
            }.allowsHitTesting(false)
            MemoryBeaconField(points: points, selected: selected, active: active, reduceMotion: staticBeacons)
                .allowsHitTesting(false).accessibilityHidden(true)
            ForEach(labels) { label in
                Button { [id = label.id, onSelect] in onSelect(id) } label: {
                    Text(MemoryCityLabel.name(label.city)).font(.system(size: AppTheme.memoryLabelFontSize, weight: .medium)).lineLimit(1)
                        .foregroundStyle(label.id == selected ? AppTheme.memoryBeaconCore : AppTheme.memoryLabelText)
                        .frame(width: label.badge.width, height: label.badge.height)
                        .background(AppTheme.memoryPanel.opacity(reduceTransparency ? 1 : 0.82), in: RoundedRectangle(cornerRadius: AppTheme.memoryLabelRadius))
                        .overlay(RoundedRectangle(cornerRadius: AppTheme.memoryLabelRadius).strokeBorder(label.id == selected ? AppTheme.memoryGold.opacity(0.5) : .white.opacity(0.10), lineWidth: 0.5))
                        .frame(width: label.frame.width, height: 44)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(label.city.place.fullName)
                    .accessibilityValue(label.id == selected ? "已选中" : "未选中")
                    .accessibilityHint("显示城市回忆预览")
                    .accessibilityIdentifier("memory_marker_\(label.city.countryCode)_\(label.city.name)")
                    .position(x: label.frame.midX, y: label.frame.midY)
            }
        }.frame(width: size.width, height: size.height)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(globe ? "memory_beacons_globe" : "memory_beacons_map")
            .accessibilityValue(active && !staticBeacons ? "呼吸中" : "静态")
    }
}
