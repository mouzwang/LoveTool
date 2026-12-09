import SwiftUI
import RealityKit
import simd
import Combine
import Metal

struct MemoryGlobePose: Equatable {
    var latitude: Double = 34
    var longitude: Double = 105
    /// Distance multiplier: 1 fits the sphere, >1 reveals a closer regional view.
    var zoom: Double = 1.18
    static let china = MemoryGlobePose()
    var direction: SIMD3<Float> { Self.point(latitude: latitude, longitude: longitude) }
    static func point(latitude: Double, longitude: Double) -> SIMD3<Float> {
        let lat = Float(latitude * .pi / 180), lon = Float(longitude * .pi / 180)
        return SIMD3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
    }
    func distance(size: CGSize) -> Float {
        let aspect = Float(max(1, size.width) / max(1, size.height))
        let halfFOV: Float = .pi / 6
        let limitingFOV = min(halfFOV, atan(tan(halfFOV) * aspect))
        return max(1.42, (1 / sin(limitingFOV) * 1.27) / Float(zoom))
    }
    func projected(latitude: Double, longitude: Double, size: CGSize) -> CGPoint? {
        let normal = Self.point(latitude: latitude, longitude: longitude)
        let d = distance(size: size)
        // A point is visible only if its normal faces the camera, including perspective limb occlusion.
        guard simd_dot(normal, direction) > 1 / d else { return nil }
        let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), direction))
        let up = simd_cross(direction, right)
        let relative = normal - direction * d
        let depth = -simd_dot(relative, direction)
        let focal = Float(size.height) / (2 * tan(Float.pi / 6))
        let x = Float(size.width / 2) + focal * simd_dot(relative, right) / depth
        let y = Float(size.height / 2) - focal * simd_dot(relative, up) / depth
        guard x > 28, x < Float(size.width) - 28, y > 24, y < Float(size.height) - 24 else { return nil }
        return CGPoint(x: CGFloat(x), y: CGFloat(y))
    }
    var accessibilityValue: String { String(format: "纬度%.1f 经度%.1f 缩放%.2f", latitude, longitude, zoom) }
}

struct MemoryEarthView: UIViewRepresentable, Animatable {
    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(pose.latitude, AnimatablePair(pose.longitude, pose.zoom)) }
        set { pose.latitude = newValue.first; pose.longitude = newValue.second.first; pose.zoom = newValue.second.second }
    }
    var pose: MemoryGlobePose
    let onFailure: (String) -> Void
    var onReady: () -> Void = {}
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> GlobeRenderView {
        let view = GlobeRenderView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(UIColor(AppTheme.memorySpace))
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableGroundingShadows, .disableAREnvironmentLighting]
        context.coordinator.configure(view, failure: onFailure, ready: onReady)
        view.onLayout = { [weak coordinator = context.coordinator] size in coordinator?.update(pose, size: size) }
        return view
    }
    func updateUIView(_ view: GlobeRenderView, context: Context) {
        let coordinator = context.coordinator
        view.onLayout = { [weak coordinator] size in coordinator?.update(pose, size: size) }
        coordinator.update(pose, size: view.bounds.size)
    }
    static func dismantleUIView(_ view: GlobeRenderView, coordinator: Coordinator) {
        coordinator.loading?.cancel()
        view.scene.anchors.removeAll()
        view.onLayout = nil
    }
    final class Coordinator {
        static var cachedMesh: MeshResource?
        static var cachedTexture: TextureResource?
        let camera = PerspectiveCamera()
        let light = DirectionalLight()
        var loading: Task<Void, Never>?
        func configure(_ view: ARView, failure: @escaping (String) -> Void, ready: @escaping () -> Void) {
            let anchor = AnchorEntity(world: .zero)
            camera.camera.fieldOfViewInDegrees = 60
            anchor.addChild(camera)
            light.light.intensity = 1500
            anchor.addChild(light)
            let fill = DirectionalLight(); fill.light.intensity = 600
            fill.look(at: .zero, from: SIMD3(-3, 1, 4), relativeTo: nil)
            anchor.addChild(fill)
            view.scene.addAnchor(anchor)
            loading = Task { @MainActor in
                do {
                    let mesh = try Self.cachedMesh ?? Self.earthMesh(); Self.cachedMesh = mesh
                    guard let url = Bundle.main.url(forResource: "earth", withExtension: "jpg") else { throw MemoryFailure.invalidImage }
                    let texture: TextureResource
                    if let cached = Self.cachedTexture { texture = cached }
                    else if #available(iOS 18.0, *) { texture = try await TextureResource(contentsOf: url) }
                    else {
                        guard let loaded = try await TextureResource.loadAsync(contentsOf: url).values.first(where: { _ in true }) else { throw MemoryFailure.invalidImage }
                        texture = loaded
                    }
                    Self.cachedTexture = texture
                    guard !Task.isCancelled else { return }
                    var material = PhysicallyBasedMaterial()
                    material.baseColor = .init(texture: .init(texture))
                    material.roughness = .init(floatLiteral: 0.9)
                    anchor.addChild(ModelEntity(mesh: mesh, materials: [material]))
                    // iOS 18 Simulator's CoreRE can crash while reflecting CustomMaterial
                    // alongside MapKit. The physical-device atmosphere remains enabled.
                    #if !targetEnvironment(simulator)
                    if let library = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary() {
                        var atmosphere = try CustomMaterial(surfaceShader: .init(named: "memoryAtmosphere", in: library), lightingModel: .unlit)
                        atmosphere.blending = .transparent(opacity: .init(floatLiteral: 1))
                        let shell = ModelEntity(mesh: mesh, materials: [atmosphere]); shell.scale = SIMD3(repeating: 1.018)
                        anchor.addChild(shell)
                    }
                    #endif
                    ready()
                } catch {
                    if !Task.isCancelled { failure("地球资源加载失败，请重新进入回忆页。") }
                }
            }
        }
        func update(_ pose: MemoryGlobePose, size: CGSize) {
            guard size.width > 0, size.height > 0 else { return }
            let position = pose.direction * pose.distance(size: size)
            camera.look(at: .zero, from: position, relativeTo: nil)
            let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), pose.direction))
            light.look(at: .zero, from: position + right * -2 + SIMD3(0, 2, 0), relativeTo: nil)
        }
        // Explicit equirectangular UVs share exactly the same coordinates as city markers.
        static func earthMesh() throws -> MeshResource {
            let rows = 96, columns = 192
            var positions: [SIMD3<Float>] = [], uv: [SIMD2<Float>] = [], indices: [UInt32] = []
            for row in 0...rows {
                for column in 0...columns {
                    positions.append(MemoryGlobePose.point(latitude: 90 - Double(row) * 180 / Double(rows), longitude: Double(column) * 360 / Double(columns) - 180))
                    uv.append(SIMD2(Float(column) / Float(columns), 1 - Float(row) / Float(rows)))
                }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + UInt32(columns + 1)
                    indices += [a, b, a + 1, a + 1, b, b + 1]
                }
            }
            var descriptor = MeshDescriptor(name: "Earth")
            descriptor.positions = MeshBuffers.Positions(positions)
            descriptor.normals = MeshBuffers.Normals(positions)
            descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uv)
            descriptor.primitives = .triangles(indices)
            return try MeshResource.generate(from: [descriptor])
        }
    }
}
final class GlobeRenderView: ARView {
    var onLayout: ((CGSize) -> Void)?
    override func layoutSubviews() { super.layoutSubviews(); onLayout?(bounds.size) }
}
