import Foundation
import RealityKit
import Testing
@testable import FootyLevels_Frontend

/// The Mesh, Dots and Solid ways of drawing a reconstructed body and ball, on a shipped lesson.
@MainActor
struct BodyStyleTests {

    private func body(highlights: [AnimatedBodyMesh.Highlight] = []) async throws -> (AnimatedBodyMesh, MotionClip) {
        let entry = try #require(LessonLibrary.lessons().first { $0.id == "chop-and-spin" })
        let clip = try await MotionClip.load(directory: entry.url.appendingPathComponent("motion", isDirectory: true))
        let mesh = try AnimatedBodyMesh(sequence: clip.sequence, indices: clip.indices,
                                        material: StageBuilder.bodyMaterial, highlights: highlights)
        return (mesh, clip)
    }

    private func fillModes(_ body: AnimatedBodyMesh) -> [MaterialParameterTypes.TriangleFillMode] {
        (body.entity.components[ModelComponent.self]?.materials ?? []).compactMap { ($0 as? SimpleMaterial)?.triangleFillMode }
    }

    @Test func meshIsTheDefaultAndTheChoiceIsRemembered() {
        let key = "body.style"
        let saved = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(BodyStyle.saved == .mesh)
        BodyStyle.saved = .dots
        #expect(BodyStyle.saved == .dots)
        UserDefaults.standard.set("hologram", forKey: key)
        #expect(BodyStyle.saved == .mesh)
    }

    @Test func eachStyleDrawsWhatItSays() async throws {
        let feet = AnimatedBodyMesh.Highlight(vertices: [0, 1, 2], material: StageBuilder.bodyMaterial)
        let (body, clip) = try await body(highlights: [feet])
        let pose = try #require(clip.pose(0))
        body.show(pose)
        let solid = body.entity.components[ModelComponent.self]?.mesh
        #expect(fillModes(body).allSatisfy { $0 == .fill })
        #expect(body.entity.components.has(GroundingShadowComponent.self))

        body.style = .mesh
        #expect(fillModes(body).allSatisfy { $0 == .lines })
        #expect(body.entity.components[ModelComponent.self]?.mesh === solid)
        #expect(!body.entity.components.has(GroundingShadowComponent.self))
        #expect(body.wireframe)

        body.style = .dots
        let dots = try #require(body.entity.components[ModelComponent.self]?.mesh)
        #expect(dots !== solid)
        #expect(fillModes(body).allSatisfy { $0 == .fill })
        // Every vertex gets a dot, and the feet keep their own material.
        let bounds = dots.bounds
        #expect(bounds.extents.y > 1)
        #expect((body.entity.components[ModelComponent.self]?.materials.count ?? 0) == 2)

        body.wireframe = false
        #expect(body.style == .solid)
        #expect(body.entity.components[ModelComponent.self]?.mesh === solid)
        #expect(body.entity.components.has(GroundingShadowComponent.self))
    }

    @Test func dotsFollowThePose() async throws {
        let (body, clip) = try await body()
        body.style = .dots
        let first = try #require(clip.pose(0)), later = try #require(clip.pose(30))
        body.show(first)
        let a = body.center
        body.show(later)
        #expect(simd_distance(a, body.center) > 0.01)
        #expect(body.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    @Test func theBallFollowsTheStyle() throws {
        let solid = StageBuilder.ballModel(radius: 0.11, style: .solid)
        let mesh = StageBuilder.ballModel(radius: 0.11, style: .mesh)
        let dots = StageBuilder.ballModel(radius: 0.11, style: .dots)
        #expect((solid.materials.first as? SimpleMaterial)?.triangleFillMode == .fill)
        #expect((mesh.materials.first as? SimpleMaterial)?.triangleFillMode == .lines)
        #expect(dots.mesh !== solid.mesh)
        // Dots sit on the ball's surface, so the ball keeps its size.
        #expect(abs(dots.mesh.bounds.extents.x - 0.22) < 0.03)
    }
}
