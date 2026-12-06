import Foundation
import Metal
import RealityKit
import SwiftUI
import UIKit

// MARK: - Body style

/// How a reconstructed body or ball is drawn. The estimate is rough in places, so the default
/// shows its structure (a mesh) rather than an opaque surface that reads as more certain.
enum BodyStyle: String, CaseIterable, Identifiable {
    case mesh, dots, solid

    var id: String { rawValue }
    var label: String {
        switch self {
        case .mesh: return "Mesh"
        case .dots: return "Dots"
        case .solid: return "Solid"
        }
    }

    private static let key = "body.style"

    /// The style chosen last, on any 3D screen.
    static var saved: BodyStyle {
        get { UserDefaults.standard.string(forKey: key).flatMap(BodyStyle.init(rawValue:)) ?? .mesh }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

// MARK: - Animated body

/// The body mesh for motion playback: one `LowLevelMesh` whose vertex buffer is
/// rewritten in place for each frame.
///
/// Frames arrive quantised to `uint16` and stay that way in memory. A clip at
/// 30 fps is ~110 KB per frame quantised versus ~590 KB as position + normal
/// floats, so decoding on demand keeps a 10-second clip near 33 MB instead of
/// ~180 MB.
@MainActor
final class AnimatedBodyMesh {
    private struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    /// One frame's slice of a decoded chunk.
    struct Pose {
        let values: [UInt16]
        let offset: Int
    }

    /// Triangles whose three corners are all in `vertices` are drawn with
    /// `material` instead of the body's, e.g. to colour the feet.
    struct Highlight {
        let vertices: Set<UInt32>
        let material: SimpleMaterial
    }

    let entity = Entity()
    /// Centre of the most recently written pose — what "Follow" tracks.
    private(set) var center: SIMD3<Float> = .zero

    private let mesh: LowLevelMesh
    /// Dots: a small octahedron at every vertex, ordered by material group like `mesh`.
    private let dotMesh: LowLevelMesh
    private let meshResource: MeshResource
    private let dotResource: MeshResource
    /// Body vertex ids in the order their dots are stored.
    private let dotOrder: [UInt32]
    private let indices: [UInt32]
    private let vertexCount: Int
    private let lowerBound: SIMD3<Float>
    /// `span / 65535` — multiplying a quantised value by this recovers metres.
    private let step: SIMD3<Float>
    /// The most recently written pose, in metres — what the overlay aligns.
    private(set) var positions: [SIMD3<Float>]
    private var normals: [SIMD3<Float>]
    /// The body's material first, then one per highlight.
    private var materials: [SimpleMaterial]
    /// Whether a pose has been written yet; before that the buffers hold garbage.
    private var hasPose = false

    init(sequence: MotionSequence, indices: [UInt32], material: SimpleMaterial,
         highlights: [Highlight] = []) throws {
        guard let highest = indices.max(), Int(highest) < sequence.vertexCount else {
            throw MeshDecodingError.indexOutOfRange
        }
        // Group triangles by material: the body, then each highlight. Normals
        // don't depend on triangle order, so the reordered list serves both.
        var groups = Array(repeating: [UInt32](), count: highlights.count + 1)
        var t = 0
        while t + 2 < indices.count {
            let a = indices[t], b = indices[t + 1], c = indices[t + 2]
            let group = highlights.firstIndex {
                $0.vertices.contains(a) && $0.vertices.contains(b) && $0.vertices.contains(c)
            }.map { $0 + 1 } ?? 0
            groups[group] += [a, b, c]
            t += 3
        }
        let indices = groups.flatMap { $0 }
        // Each vertex once, in the group of the first highlight that holds it, for Dots.
        var dotGroups = Array(repeating: [UInt32](), count: highlights.count + 1)
        for vertex in 0..<UInt32(sequence.vertexCount) {
            let group = highlights.firstIndex { $0.vertices.contains(vertex) }.map { $0 + 1 } ?? 0
            dotGroups[group].append(vertex)
        }
        self.indices = indices
        self.dotOrder = dotGroups.flatMap { $0 }
        self.vertexCount = sequence.vertexCount
        self.lowerBound = sequence.lowerBound
        self.step = sequence.extent / 65535
        self.positions = Array(repeating: .zero, count: sequence.vertexCount)
        self.normals = Array(repeating: .zero, count: sequence.vertexCount)
        self.materials = [material] + highlights.map(\.material)

        // The global bounds cover every frame, so they never need updating —
        // culling stays correct however the body moves.
        let bounds = BoundingBox(min: sequence.lowerBound - Dots.radius, max: sequence.upperBound + Dots.radius)
        mesh = try Self.makeMesh(vertexCount: sequence.vertexCount, indices: indices,
                                 groupSizes: groups.map(\.count), bounds: bounds)
        dotMesh = try Self.makeMesh(vertexCount: sequence.vertexCount * Dots.corners.count,
                                    indices: Dots.indices(count: sequence.vertexCount),
                                    groupSizes: dotGroups.map { $0.count * Dots.faces.count * 3 }, bounds: bounds)
        meshResource = try MeshResource(from: mesh)
        dotResource = try MeshResource(from: dotMesh)
        entity.name = "body"
        entity.components.set(ModelComponent(mesh: meshResource, materials: materials))
        entity.components.set(GroundingShadowComponent(castsShadow: true))
        if StageBuilder.isBodyTint(material.color.tint) {
            entity.components.set(StageAppearanceComponent(materialIndex: 0, color: SL.bodyTint))
        }
        // The vertex buffer is uninitialised until the first `show`, and would
        // render as garbage. The caller enables it once a real pose is written.
        entity.isEnabled = false
    }

    private static func makeMesh(vertexCount: Int, indices: [UInt32], groupSizes: [Int],
                                 bounds: BoundingBox) throws -> LowLevelMesh {
        var descriptor = LowLevelMesh.Descriptor()
        descriptor.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.position)!),
            .init(semantic: .normal, format: .float3, offset: MemoryLayout<Vertex>.offset(of: \.normal)!),
        ]
        descriptor.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        descriptor.indexType = .uint32
        descriptor.vertexCapacity = vertexCount
        descriptor.indexCapacity = indices.count
        let mesh = try LowLevelMesh(descriptor: descriptor)
        mesh.withUnsafeMutableIndices { raw in
            _ = raw.bindMemory(to: UInt32.self).initialize(from: indices)
        }
        var parts: [LowLevelMesh.Part] = [], offset = 0
        for (index, size) in groupSizes.enumerated() where size > 0 {
            parts.append(LowLevelMesh.Part(indexOffset: offset * MemoryLayout<UInt32>.stride, indexCount: size,
                                           topology: .triangle, materialIndex: index, bounds: bounds))
            offset += size
        }
        mesh.parts.replaceAll(parts)
        return mesh
    }

    /// Replaces the highlights' materials (same count and order as at init), e.g.
    /// when the foot that works the ball changes between skills or frames.
    func setHighlightMaterials(_ highlights: [SimpleMaterial]) {
        guard highlights.count == materials.count - 1 else { return }
        if let appearance = entity.components[StageAppearanceComponent.self],
           materials.indices.contains(appearance.materialIndex) {
            materials[appearance.materialIndex].color.tint = StageBuilder.resolvedColor(appearance.color)
        }
        materials = [materials[0]] + highlights.map { material in
            var m = material
            m.triangleFillMode = style == .mesh ? .lines : .fill
            return m
        }
        entity.components[ModelComponent.self]?.materials = materials
    }

    /// Mesh draws the triangles' edges, Dots a small dot at every vertex, Solid the surface.
    var style = BodyStyle.solid {
        didSet {
            guard style != oldValue else { return }
            if let appearance = entity.components[StageAppearanceComponent.self],
               materials.indices.contains(appearance.materialIndex) {
                materials[appearance.materialIndex].color.tint = StageBuilder.resolvedColor(appearance.color)
            }
            for index in materials.indices {
                materials[index].triangleFillMode = style == .mesh ? .lines : .fill
            }
            entity.components.set(ModelComponent(mesh: style == .dots ? dotResource : meshResource, materials: materials))
            // An outline or a point cloud casts no sensible shadow.
            if style == .solid {
                entity.components.set(GroundingShadowComponent(castsShadow: true))
            } else {
                entity.components.remove(GroundingShadowComponent.self)
            }
            if hasPose { upload() }
        }
    }

    /// The older on/off switch: on is Mesh, off is Solid.
    var wireframe: Bool {
        get { style == .mesh }
        set { style = newValue ? .mesh : .solid }
    }

    /// Decodes a pose, optionally blended toward the next one, and writes it
    /// with fresh normals into the GPU vertex buffer.
    ///
    /// Blending is what keeps half- and quarter-speed playback smooth: the
    /// video advances between the 30 fps samples, and the mesh follows.
    func show(_ pose: Pose, blendingTo next: Pose? = nil, amount: Float = 0) {
        let valueCount = vertexCount * 3
        guard pose.offset >= 0, pose.offset + valueCount <= pose.values.count else { return }
        let target = next.flatMap { $0.offset >= 0 && $0.offset + valueCount <= $0.values.count ? $0 : nil }
        let t = target == nil ? 0 : Swift.min(Swift.max(amount, 0), 1)

        let low = lowerBound, step = step, count = vertexCount
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)

        pose.values.withUnsafeBufferPointer { a in
            (target?.values ?? pose.values).withUnsafeBufferPointer { b in
                positions.withUnsafeMutableBufferPointer { p in
                    let ao = pose.offset, bo = target?.offset ?? pose.offset
                    for i in 0..<count {
                        let ia = ao + i * 3, ib = bo + i * 3
                        var q = SIMD3(Float(a[ia]), Float(a[ia + 1]), Float(a[ia + 2]))
                        if t > 0 {
                            let r = SIMD3(Float(b[ib]), Float(b[ib + 1]), Float(b[ib + 2]))
                            q += (r - q) * t
                        }
                        let point = low + q * step
                        p[i] = point
                        lo = simd_min(lo, point)
                        hi = simd_max(hi, point)
                    }
                }
            }
        }
        center = (lo + hi) / 2
        hasPose = true
        upload()
    }

    /// Writes `positions` into the mesh the current style draws.
    private func upload() {
        if style == .dots {
            dotMesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
                let vertices = raw.bindMemory(to: Vertex.self)
                let corners = Dots.corners, stride = corners.count
                positions.withUnsafeBufferPointer { p in
                    for (slot, vertex) in dotOrder.enumerated() {
                        let centre = p[Int(vertex)], base = slot * stride
                        for (k, corner) in corners.enumerated() {
                            vertices[base + k] = Vertex(position: centre + corner * Dots.radius, normal: corner)
                        }
                    }
                }
            }
            return
        }
        let count = vertexCount
        positions.withUnsafeBufferPointer { p in
            indices.withUnsafeBufferPointer { i in
                normals.withUnsafeMutableBufferPointer { n in
                    MeshNormals.compute(positions: p, indices: i, into: n)
                }
            }
        }
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: Vertex.self)
            positions.withUnsafeBufferPointer { p in
                normals.withUnsafeBufferPointer { n in
                    for i in 0..<count {
                        vertices[i] = Vertex(position: p[i], normal: n[i])
                    }
                }
            }
        }
    }
}

/// The small octahedron Dots draws at each vertex, readable from any angle.
enum Dots {
    /// Half the dot's width, in metres: big enough to read, small enough not to merge.
    static let radius: Float = 0.0065
    static let corners: [SIMD3<Float>] = [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]
    static let faces: [(UInt32, UInt32, UInt32)] = [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4),
                                                    (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)]

    /// Triangle indices for `count` octahedra stored one after another.
    static func indices(count: Int) -> [UInt32] {
        var out: [UInt32] = []
        out.reserveCapacity(count * faces.count * 3)
        for dot in 0..<UInt32(count) {
            let base = dot * UInt32(corners.count)
            for (a, b, c) in faces { out += [base + a, base + b, base + c] }
        }
        return out
    }
}

/// Tags an entity whose material at `materialIndex` should re-resolve its dynamic
/// `UIColor` whenever the app switches between Light and Dark Mode live.
struct StageAppearanceComponent: Component {
    let materialIndex: Int
    let color: UIColor
}

// MARK: - Stage

/// Builds a scene in the backend's own space — Y-up metres with the floor at
/// y = 0 — so the grid, body and ball agree without any rescaling. The camera
/// rig does the framing instead.
enum StageBuilder {
    /// Neutral floor lines that read on the light and the dark stage.
    static let gridTint = UIColor(light: "ABABAB", dark: "3C3C3C")

    /// Last observed SwiftUI appearance, so newly built scenes match immediately.
    @MainActor static var currentColorScheme: ColorScheme?

    @MainActor
    static func resolvedColor(_ color: UIColor, for colorScheme: ColorScheme? = nil) -> UIColor {
        guard let active = colorScheme ?? currentColorScheme else { return color }
        let style: UIUserInterfaceStyle = active == .dark ? .dark : .light
        return color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    @MainActor
    static func isBodyTint(_ color: UIColor) -> Bool {
        if color === SL.bodyTint || color == SL.bodyTint { return true }
        let light = SL.bodyTint.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        let dark = SL.bodyTint.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        return color == light || color == dark
    }

    /// Re-resolves dynamic RealityKit tints (body + ground grid) when Light ↔ Dark
    /// changes while a stage is live on screen.
    @MainActor
    static func refreshAppearance(of root: Entity, for colorScheme: ColorScheme) {
        currentColorScheme = colorScheme
        applyAppearance(to: root, for: colorScheme)
    }

    @MainActor
    private static func applyAppearance(to entity: Entity, for colorScheme: ColorScheme) {
        if let appearance = entity.components[StageAppearanceComponent.self],
           var model = entity.components[ModelComponent.self],
           model.materials.indices.contains(appearance.materialIndex) {
            let tint = resolvedColor(appearance.color, for: colorScheme)
            if let existing = model.materials[appearance.materialIndex] as? SimpleMaterial {
                var fresh = existing
                fresh.color = .init(tint: tint, texture: existing.color.texture)
                model.materials[appearance.materialIndex] = fresh
                entity.components.set(model)
            } else if let existing = model.materials[appearance.materialIndex] as? UnlitMaterial {
                var fresh = UnlitMaterial()
                fresh.color = .init(tint: tint, texture: existing.color.texture)
                fresh.blending = existing.blending
                fresh.faceCulling = existing.faceCulling
                model.materials[appearance.materialIndex] = fresh
                entity.components.set(model)
            }
        }
        for child in entity.children {
            applyAppearance(to: child, for: colorScheme)
        }
    }

    @MainActor
    static func makeStage(content: [Entity], floorCenter: SIMD3<Float>, floorSize: Float,
                          cellSize: Float = 0.25) async -> (root: Entity, ground: Entity?) {
        let root = Entity()
        root.name = "stage"
        for entity in content {
            root.addChild(entity)
        }

        var grid = GroundGridBuilder()
        grid.extent = floorSize
        grid.divisions = Swift.max(8, Int((floorSize / cellSize).rounded()))
        // Keep ~20 px per cell however large the floor is.
        grid.resolution = Swift.min(4096, Swift.max(512, grid.divisions * 20))
        grid.lineWidth = 1.6
        grid.solidRadius = 0.2
        grid.tint = resolvedColor(gridTint)

        var ground: Entity?
        if let entity = try? await grid.makeEntity() {
            entity.position = SIMD3(floorCenter.x, -0.002, floorCenter.z)
            entity.components.set(StageAppearanceComponent(materialIndex: 0, color: gridTint))
            root.addChild(entity)
            ground = entity
        }
        return (root, ground)
    }

    @MainActor
    static var bodyMaterial: SimpleMaterial {
        var material = SimpleMaterial()
        material.color = .init(tint: resolvedColor(SL.bodyTint))
        material.roughness = 0.75
        material.metallic = 0.04
        // SAM 3D Body meshes are not always closed; draw both sides.
        material.faceCulling = .none
        return material
    }

    /// The ball in a body style: a sphere, its wire outline, or points spread over its surface.
    @MainActor
    static func ballModel(radius: Float, style: BodyStyle) -> ModelComponent {
        var material = ballMaterial
        material.triangleFillMode = style == .mesh ? .lines : .fill
        if style == .dots, let dots = try? sphereDots(radius: radius, count: 160) {
            return ModelComponent(mesh: dots, materials: [material])
        }
        return ModelComponent(mesh: .generateSphere(radius: radius), materials: [material])
    }

    /// `count` dots spread evenly over a sphere (a Fibonacci lattice).
    @MainActor
    private static func sphereDots(radius: Float, count: Int) throws -> MeshResource {
        let golden = Float.pi * (3 - Float(5).squareRoot())
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        for i in 0..<count {
            let y = 1 - 2 * (Float(i) + 0.5) / Float(count)
            let ring = (1 - y * y).squareRoot(), angle = golden * Float(i)
            let centre = SIMD3(cos(angle) * ring, y, sin(angle) * ring) * radius
            for corner in Dots.corners {
                positions.append(centre + corner * Dots.radius * 0.8)
                normals.append(corner)
            }
        }
        var descriptor = MeshDescriptor(name: "ball-dots")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(Dots.indices(count: count))
        return try MeshResource.generate(from: [descriptor])
    }

    static var ballMaterial: SimpleMaterial {
        var material = SimpleMaterial()
        material.color = .init(tint: .white)
        material.roughness = 0.8
        material.metallic = 0
        return material
    }

    /// Key light from above and in front, as in the web viewer.
    @MainActor
    static func makeKeyLight() -> Entity {
        let light = Entity()
        light.name = "key-light"
        light.components.set(DirectionalLightComponent(color: UIColor(red: 1, green: 0.98, blue: 0.94, alpha: 1),
                                                       intensity: 2600))
        light.components.set(DirectionalLightComponent.Shadow(maximumDistance: 12, depthBias: 1))
        light.look(at: .zero, from: SIMD3(-3, 12, 8), relativeTo: nil)
        return light
    }
}

// MARK: - Camera

/// The web viewer's preset angles. "Source" looks from where the filming
/// camera stood, down the backend's +z axis.
enum CameraAngle: String, CaseIterable, Identifiable {
    case source = "Source", left = "Left", right = "Right", back = "Back", above = "Above"

    var id: String { rawValue }

    /// (yaw, pitch) in radians, matching `setCamera` in `MotionViewer.tsx`.
    var orientation: (yaw: Float, pitch: Float) {
        let level = atan(Float(0.12))
        switch self {
        case .source: return (0, level)
        case .left: return (-.pi / 2, level)
        case .right: return (.pi / 2, level)
        case .back: return (.pi, level)
        case .above: return (0, .pi / 2 - 0.001)
        }
    }
}

/// A camera orbiting a target, driven by gestures, presets and "Follow".
///
/// RealityKit's built-in `.orbit` controls can't be positioned from code, so
/// this owns the camera entity and places it itself.
@MainActor
final class OrbitCamera {
    let entity = Entity()

    var target: SIMD3<Float> = [0, 0.9, 0] { didSet { apply() } }
    /// World-space vertical framing offset added to `target` (positive lifts the aim
    /// point, shifting the avatar lower in the viewport away from top overlays).
    var verticalTargetOffset: Float = 0 { didSet { apply() } }
    /// Multiplies the effective camera distance without changing the user's zoom level,
    /// e.g. pulling back slightly when a bottom sheet shrinks the visible stage band.
    var distanceMultiplier: Float = 1 { didSet { apply() } }
    private(set) var yaw: Float = 0
    private(set) var pitch: Float = CameraAngle.source.orientation.pitch
    private(set) var distance: Float = 4.1
    var distanceRange: ClosedRange<Float> = 0.7...25
    /// Turntable spin for the key-frame pose view, in radians per second.
    var autoRotate = false

    /// Where a preset puts the camera; also what "reset" returns to.
    var homeDistance: Float = 4.1

    /// When set, the camera stays at this yaw and `onTurn` gets the orbit's
    /// turn instead, so a scene with several bodies side by side can spin each
    /// one in place rather than swing the camera around all of them.
    var fixedYaw: Float? { didSet { apply() } }
    var onTurn: ((Float) -> Void)? { didSet { apply() } }

    private var updates: EventSubscription?

    init() {
        entity.name = "orbit-camera"
        var camera = PerspectiveCameraComponent()
        camera.fieldOfViewInDegrees = 38
        camera.near = 0.01
        camera.far = 200
        entity.components.set(camera)
        apply()
    }

    func show(_ angle: CameraAngle) {
        (yaw, pitch) = angle.orientation
        distance = homeDistance
        apply()
    }

    /// Moves `target` toward `point`, snapping immediately when `smoothing >= 1` or
    /// when the player jumps more than 0.8 m (cuts, loops, seeks, initial frame) so
    /// Follow never lags behind and leaves the avatar off-frame.
    func track(_ point: SIMD3<Float>, smoothing: Float = 1) {
        let alpha = Swift.min(Swift.max(smoothing, 0), 1)
        if alpha >= 1 || simd_distance(target, point) > 0.8 {
            target = point
        } else {
            target += (point - target) * alpha
        }
    }

    /// Takes another camera's angle and distance but keeps this one's target,
    /// so two stages side by side view their bodies from the same direction.
    func match(_ other: OrbitCamera) {
        (yaw, pitch, distance) = (other.yaw, other.pitch, other.distance)
        apply()
    }

    /// Adds a drag, in points, to the orbit angles.
    func orbit(from start: (yaw: Float, pitch: Float), translation: CGSize) {
        yaw = start.yaw - Float(translation.width) * 0.008
        pitch = Swift.min(Swift.max(start.pitch + Float(translation.height) * 0.008, -0.15), .pi / 2 - 0.001)
        apply()
    }

    var orientation: (yaw: Float, pitch: Float) { (yaw, pitch) }

    func zoom(from start: Float, magnification: CGFloat) {
        distance = Swift.min(Swift.max(start / Float(Swift.max(magnification, 0.01)), distanceRange.lowerBound),
                             distanceRange.upperBound)
        apply()
    }

    var currentDistance: Float { distance }

    /// Ticks auto-rotation from the scene's update loop.
    func attach(to content: RealityViewCameraContent) {
        updates = content.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.autoRotate else { return }
                self.yaw += Float(event.deltaTime) * 0.5
                self.apply()
            }
        }
    }

    private func apply() {
        let aim = target + SIMD3(0, verticalTargetOffset, 0)
        let effectiveDistance = distance * Swift.max(distanceMultiplier, 0.25)
        let viewYaw = fixedYaw ?? yaw
        let direction = SIMD3(cos(pitch) * sin(viewYaw), sin(pitch), cos(pitch) * cos(viewYaw))
        entity.look(at: aim, from: aim + direction * effectiveDistance, relativeTo: nil)
        if let fixedYaw { onTurn?(yaw - fixedYaw) }
    }
}
