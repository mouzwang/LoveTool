import SwiftUI
import UIKit

/// Only the glow layers animate. Neither MapKit, labels nor their layout is
/// invalidated on each animation frame.
struct MemoryBeaconField: UIViewRepresentable {
    let points: [MemoryMapPoint]
    let selected: String?
    let active: Bool
    let reduceMotion: Bool
    func makeUIView(context: Context) -> MemoryBeaconView { MemoryBeaconView() }
    func updateUIView(_ view: MemoryBeaconView, context: Context) {
        view.update(points: points, selected: selected, active: active && !reduceMotion)
    }
    static func dismantleUIView(_ view: MemoryBeaconView, coordinator: ()) { view.stop() }
}

final class MemoryBeaconView: UIView {
    private final class Beacon {
        let container = CALayer()
        let glow = CAGradientLayer()
        let core = CAShapeLayer()
        var selected = false
        init() {
            let gold = UIColor(AppTheme.memoryGold)
            glow.type = .radial
            glow.colors = [gold.withAlphaComponent(0.52).cgColor, gold.withAlphaComponent(0.16).cgColor, gold.withAlphaComponent(0).cgColor]
            glow.locations = [0, 0.4, 1]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
            glow.opacity = 0.5
            core.fillColor = UIColor(AppTheme.memoryBeaconCore).cgColor
            core.strokeColor = gold.cgColor; core.lineWidth = 1.2
            core.shadowColor = gold.cgColor; core.shadowOpacity = 0.6
            core.shadowRadius = 3; core.shadowOffset = .zero
            container.addSublayer(glow); container.addSublayer(core)
        }
    }
    private var beacons: [String: Beacon] = [:]
    private var active = false
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear; isUserInteractionEnabled = false
        isAccessibilityElement = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func update(points: [MemoryMapPoint], selected: String?, active: Bool) {
        self.active = active
        let ids = Set(points.map(\.id))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for id in Array(beacons.keys) where !ids.contains(id) {
            beacons.removeValue(forKey: id)?.container.removeFromSuperlayer()
        }
        for point in points {
            let beacon = beacons[point.id] ?? Beacon()
            if beacons[point.id] == nil { beacons[point.id] = beacon; layer.addSublayer(beacon.container) }
            let changesShape = beacons[point.id] == nil || beacon.core.path == nil || beacon.selected != (point.id == selected)
            beacon.selected = point.id == selected
            beacon.container.position = point.point
            guard changesShape else { continue }
            let halo: CGFloat = beacon.selected ? 32 : 26
            beacon.glow.bounds = CGRect(x: 0, y: 0, width: halo, height: halo)
            let radius: CGFloat = beacon.selected ? 3.6 : 2.7
            beacon.core.path = UIBezierPath(ovalIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)).cgPath
            beacon.core.shadowPath = beacon.core.path
        }
        CATransaction.commit()
        refreshAnimations()
    }
    override func didMoveToWindow() { super.didMoveToWindow(); refreshAnimations() }
    private func refreshAnimations() {
        let shouldAnimate = active && window != nil
        for (id, beacon) in beacons {
            if shouldAnimate {
                guard beacon.glow.animation(forKey: "breathing") == nil else { continue }
                let brightness = CABasicAnimation(keyPath: "opacity")
                brightness.fromValue = 0.28; brightness.toValue = 0.95
                let expansion = CABasicAnimation(keyPath: "transform.scale")
                expansion.fromValue = 0.78; expansion.toValue = 1.22
                let group = CAAnimationGroup()
                group.animations = [brightness, expansion]
                group.duration = AppTheme.memoryBeaconHalfCycle
                group.autoreverses = true; group.repeatCount = .infinity
                group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                // Stable phase offsets feel organic and survive camera updates.
                let phase = id.utf8.reduce(0) { ($0 + Int($1)) % 13 }
                group.timeOffset = Double(phase) / 13 * group.duration * 2
                beacon.glow.add(group, forKey: "breathing")
            } else {
                beacon.glow.removeAnimation(forKey: "breathing")
            }
        }
    }
    func stop() {
        active = false
        beacons.values.forEach { $0.glow.removeAllAnimations() }
    }
}
