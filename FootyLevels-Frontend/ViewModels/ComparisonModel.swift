import AVFoundation
import Foundation
import Observation
import RealityKit
import UIKit

/// Two clips' bodies compared in 3D — A in blue, B in orange — either
/// overlaid in one scene with B moved onto A's center of mass, or side by side.
///
/// Each clip keeps its own clock: its video plays, pauses and scrubs on its
/// own, and its body follows it, so two attempts are lined up by scrubbing
/// each one to the moment to compare. Both layouts draw into a single
/// RealityView — side by side, the two bodies stand apart in one scene and
/// turn in place together — because two live RealityViews don't reliably both
/// redraw. Each layout keeps its own pair of bodies, so switching never moves a
/// live mesh between scenes, and the motion itself is loaded once and shared.
/// Nothing here scores or judges either movement.
@MainActor
@Observable
final class ComparisonModel {

    enum LoadState: Equatable {
        case loading(String)
        case ready
        case failed(String)
    }

    enum Layout: String, CaseIterable, Identifiable {
        case overlay = "Overlay"
        case sideBySide = "Side by side"

        var id: String { rawValue }
    }

    enum ComparisonError: LocalizedError {
        case motionMissing

        var errorDescription: String? { "Both videos need their 3D motion built before they can be compared." }
    }

    /// A transparency of 1 would hide a body completely.
    static let maxTransparency = 0.9
    /// Meters between the two bodies' centers side by side.
    static let sideSpacing: Float = 1.5

    let firstSelection: OverlaySelection
    let secondSelection: OverlaySelection

    var firstTitle: String { firstSelection.title }
    var secondTitle: String { secondSelection.title }

    /// A's video and clock.
    private(set) var playback: PlaybackController
    /// B's video and clock, independent of A's.
    private(set) var secondPlayback: PlaybackController

    var state: LoadState = .loading("Loading both motions…")
    private(set) var layout: Layout = .overlay
    /// Both bodies in one scene, overlaid.
    private(set) var overlayRoot: Entity?
    /// Both bodies in one scene, side by side; built the first time it's shown.
    private(set) var sideRoot: Entity?
    var angle: CameraAngle = .source
    /// A's frame, for the stage label.
    var currentFrame = 0
    var firstMissing = false
    var secondMissing = false

    /// Overlay only; side by side, both bodies are solid. 0 is solid.
    var firstTransparency = 0.1 { didSet { applyTransparency() } }
    var secondTransparency = 0.45 { didSet { applyTransparency() } }
    /// Degrees B is turned about the vertical axis through its center of mass.
    var turn = 0.0 { didSet { place() } }
    /// Overlay only: pins B's center of mass to A's in every frame.
    var locksCenterOfMass = true { didSet { place() } }
    var follow = true { didSet { place() } }

    @ObservationIgnored let camera = OrbitCamera()
    /// Side by side: stays facing the pair and turns each body in place instead.
    @ObservationIgnored let sideCamera = OrbitCamera()
    @ObservationIgnored private var clips: (first: ComparisonMotionClip, second: ComparisonMotionClip)?
    @ObservationIgnored private var overlayBodies: (first: AnimatedBodyMesh, second: AnimatedBodyMesh)?
    /// Built the first time side by side is shown.
    @ObservationIgnored private var sideBodies: (first: AnimatedBodyMesh, second: AnimatedBodyMesh)?
    /// Side by side: each body's turntable, and inside it the body moved onto the turntable's center.
    @ObservationIgnored private var sideSlots: (first: (turntable: Entity, content: Entity),
                                                second: (turntable: Entity, content: Entity))?
    /// The last known centers, so a body holds still while it has no pose.
    @ObservationIgnored private var firstCenter: SIMD3<Float>?
    @ObservationIgnored private var secondCenter: SIMD3<Float>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var sideStage: Task<Entity, Never>?
    @ObservationIgnored private var timeObservers: [(player: AVPlayer, token: Any)] = []
    @ObservationIgnored private var background: [Task<Void, Never>] = []

    convenience init(first: SkillLabProject, second: SkillLabProject) throws {
        try self.init(first: .local(first), second: .local(second))
    }

    init(first: OverlaySelection, second: OverlaySelection) throws {
        self.firstSelection = first
        self.secondSelection = second
        playback = try Self.makePlayback(first)
        secondPlayback = try Self.makePlayback(second)
    }

    /// A cloud clip's video URL is only known once its motion has loaded, so
    /// it starts on a placeholder that `load()` replaces.
    private static func makePlayback(_ selection: OverlaySelection) throws -> PlaybackController {
        switch selection {
        case .local(let project):
            return PlaybackController(url: try SkillLabClient.shared.url(for: project.video.url),
                                      duration: project.video.duration)
        case .cloud(let project, _):
            return PlaybackController(url: URL(fileURLWithPath: "/dev/null"),
                                      duration: project.preparedMedia?.duration ?? 1)
        }
    }

    // MARK: - Loading

    func load() async {
        guard !started else { return }
        started = true
        do {
            async let loadFirst = loadSelection(firstSelection)
            async let loadSecond = loadSelection(secondSelection)
            let loadedFirst = try await loadFirst
            let loadedSecond = try await loadSecond

            if let url = loadedFirst.videoURL {
                playback.teardown()
                playback = PlaybackController(url: url, duration: loadedFirst.clip.sequence.duration)
            }
            if let url = loadedSecond.videoURL {
                secondPlayback.teardown()
                secondPlayback = PlaybackController(url: url, duration: loadedSecond.clip.sequence.duration)
            }

            let clips = (first: loadedFirst.clip, second: loadedSecond.clip)
            let bodies = try makeBodies(clips, names: ("overlay-first", "overlay-second"))
            self.clips = clips
            overlayBodies = bodies
            applyTransparency()

            // Fetch the rest of both clips, and work out every frame's center
            // off the main thread, while the scene is being built.
            background = [clips.first, clips.second].map { clip in
                Task { [weak self] in
                    await clip.fillCenters()
                    await clip.loadRemainingChunks {
                        self?.redraw()
                        Task { await clip.fillCenters() }
                    }
                    await clip.fillCenters()
                }
            }

            // The floor follows A; B is moved onto A, so it stands on the same floor.
            let stage = await StageBuilder.makeStage(content: [bodies.first.entity, bodies.second.entity],
                                                     floorCenter: Self.floorCenter(clips.first),
                                                     floorSize: Self.floorSize(clips.first))
            overlayRoot = stage.root
            camera.homeDistance = 4.1
            sideCamera.homeDistance = 5.4
            sideCamera.fixedYaw = 0
            for orbit in [camera, sideCamera] {
                orbit.distanceRange = 0.7...25
                orbit.show(.source)
            }

            redraw()
            // Two clips are rarely filmed from the same side.
            matchFacing()
            observePlayback()
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func loadSelection(_ selection: OverlaySelection) async throws -> (clip: ComparisonMotionClip, videoURL: URL?) {
        switch selection {
        case .local(let project):
            guard let path = project.motion?.sequenceUrl else { throw ComparisonError.motionMissing }
            let clip = try await MotionClip.load(projectId: project.id, sequencePath: path)
            return (ComparisonMotionClip(motionClip: clip), nil)
        case .cloud(let project, let status):
            guard case .ready(let reconId) = status else { throw ComparisonError.motionMissing }
            guard let url = ApplicationEnvironment.apiBaseURL else { throw AccountAPIError.notConfigured }
            let client = try CloudReconstructionClient(apiURL: url,
                                                       credentials: FirebaseAPICredentials.shared,
                                                       environment: .current)
            let (result, job, assets) = try await client.motionResult(reconId, project: project)
            let source = PrivateMotionAssetSource(result: result, job: job, assets: assets)
            do {
                let clip = try await ComparisonMotionClip.load(privateSource: source)
                let videoURL = try await source.videoURL()
                return (clip, videoURL)
            } catch {
                source.close()
                throw error
            }
        }
    }

    private func makeBodies(_ clips: (first: ComparisonMotionClip, second: ComparisonMotionClip),
                            names: (String, String)) throws -> (first: AnimatedBodyMesh, second: AnimatedBodyMesh) {
        (first: try makeBody(clips.first, color: SL.overlayFirst, name: names.0),
         second: try makeBody(clips.second, color: SL.overlaySecond, name: names.1))
    }

    private func makeBody(_ clip: ComparisonMotionClip, color: UIColor, name: String) throws -> AnimatedBodyMesh {
        var material = StageBuilder.bodyMaterial
        material.color = .init(tint: color)
        let body = try AnimatedBodyMesh(sequence: clip.sequence, indices: clip.indices, material: material)
        body.entity.name = name
        return body
    }

    /// The pair drawn in the current layout; the other pair isn't updated.
    private var bodies: (first: AnimatedBodyMesh, second: AnimatedBodyMesh)? {
        layout == .sideBySide ? sideBodies : overlayBodies
    }

    private static func floorCenter(_ clip: ComparisonMotionClip) -> SIMD3<Float> {
        (clip.sequence.lowerBound + clip.sequence.upperBound) / 2
    }

    private static func floorSize(_ clip: ComparisonMotionClip) -> Float {
        Swift.max(clip.sequence.extent.x, clip.sequence.extent.z) + 10
    }

    // MARK: - Layout

    /// Shows `layout`, building the side-by-side scene and its bodies the
    /// first time it's needed.
    func setLayout(_ layout: Layout) async {
        guard let clips else {
            self.layout = layout
            return
        }
        if layout == .sideBySide, sideStage == nil {
            sideStage = Task { await makeSideStage(clips) }
        }
        if layout == .sideBySide, let root = await sideStage?.value {
            sideRoot = root
        }
        self.layout = layout
        redraw()
    }

    /// One scene with a turntable for each body, A on the left and B on the
    /// right. Orbiting turns both turntables rather than moving the camera, so
    /// each body is seen from the same direction however far apart they stand.
    private func makeSideStage(_ clips: (first: ComparisonMotionClip, second: ComparisonMotionClip)) async -> Entity {
        guard let bodies = try? makeBodies(clips, names: ("side-first", "side-second")) else { return Entity() }
        sideBodies = bodies
        func slot(_ body: AnimatedBodyMesh, x: Float, name: String) -> (turntable: Entity, content: Entity) {
            let turntable = Entity()
            turntable.name = name
            turntable.position = [x, 0, 0]
            let content = Entity()
            content.addChild(body.entity)
            turntable.addChild(content)
            return (turntable, content)
        }
        let first = slot(bodies.first, x: -Self.sideSpacing / 2, name: "side-slot-first")
        let second = slot(bodies.second, x: Self.sideSpacing / 2, name: "side-slot-second")
        sideSlots = (first, second)
        let stage = await StageBuilder.makeStage(content: [first.turntable, second.turntable],
                                                 floorCenter: .zero, floorSize: 8)
        sideCamera.target = [0, 0.9, 0]
        sideCamera.onTurn = { [weak self] turn in self?.turnSlots(by: turn) }
        return stage.root
    }

    private func turnSlots(by turn: Float) {
        guard let sideSlots else { return }
        // Seeing a body from `turn` round is the same as turning it the other way.
        let rotation = simd_quatf(angle: -turn, axis: [0, 1, 0])
        sideSlots.first.turntable.orientation = rotation
        sideSlots.second.turntable.orientation = rotation
    }

    // MARK: - Controls

    func show(_ angle: CameraAngle) {
        self.angle = angle
        for orbit in [camera, sideCamera] {
            orbit.show(angle)
        }
    }

    /// Plays both clips if either is paused, otherwise pauses both.
    func toggleBoth() {
        if playback.isPlaying && secondPlayback.isPlaying {
            pause()
        } else {
            for clock in [playback, secondPlayback] where !clock.isPlaying { clock.togglePlayback() }
        }
    }

    /// Turns B to face the way A faces in the current frame.
    func matchFacing() {
        guard let clips, let bodies, bodies.first.entity.isEnabled, bodies.second.entity.isEnabled,
              let yaw = OverlayAlignment.facingYaw(aligning: bodies.second.positions,
                                                   about: center(of: bodies.second, in: clips.second),
                                                   to: bodies.first.positions,
                                                   about: center(of: bodies.first, in: clips.first)) else { return }
        turn = (Double(yaw) * 180 / .pi).rounded()
    }

    var canMatchFacing: Bool { state == .ready && !firstMissing && !secondMissing }

    /// Overlay bodies only: side by side, each body is solid.
    private func applyTransparency() {
        guard let bodies = overlayBodies else { return }
        for (body, transparency) in [(bodies.first, firstTransparency), (bodies.second, secondTransparency)] {
            let clamped = Swift.min(Swift.max(transparency, 0), Self.maxTransparency)
            body.entity.components.set(OpacityComponent(opacity: Float(1 - clamped)))
        }
    }

    // MARK: - Playback

    /// Each body follows its own video: playing, scrubbing or seeking it.
    private func observePlayback() {
        let interval = CMTime(value: 1, timescale: 60)
        for (player, isFirst) in [(playback.player, true), (secondPlayback.player, false)] {
            let token = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if isFirst { self.renderFirst(time: time.seconds) } else { self.renderSecond(time: time.seconds) }
                    self.place()
                }
            }
            timeObservers.append((player, token))
        }
    }

    /// Redraws both bodies at their clocks' current times, e.g. after a seek
    /// or a control changed.
    func redraw() {
        renderFirst(time: playback.currentTime)
        renderSecond(time: secondPlayback.currentTime)
        place()
    }

    private func renderFirst(time: Double) {
        guard let clips, let bodies else { return }
        let sample = clips.first.sequence.sample(at: time.isFinite ? time : 0)
        let shown = show(bodies.first, clip: clips.first, sample: sample)
        if let index = sample?.index, index != currentFrame { currentFrame = index }
        let missing = sample.map { !clips.first.sequence.frames[$0.index].valid } ?? true
        if missing != firstMissing { firstMissing = missing }
        if shown, let sample, let center = clips.first.center(at: sample) { firstCenter = center }
    }

    private func renderSecond(time: Double) {
        guard let clips, let bodies else { return }
        let sample = clips.second.sequence.sample(at: time.isFinite ? time : 0)
        let shown = show(bodies.second, clip: clips.second, sample: sample)
        let missing = sample.map { !clips.second.sequence.frames[$0.index].valid } ?? true
        if missing != secondMissing { secondMissing = missing }
        if shown, let sample, let center = clips.second.center(at: sample) { secondCenter = center }
    }

    /// Positions the bodies and the camera from the latest centers. Cheap:
    /// transforms only, so it runs whenever either body moves.
    private func place() {
        guard let bodies else { return }
        let yaw = Float(turn * .pi / 180)
        switch layout {
        case .overlay:
            if let secondCenter {
                // B can be moved onto A, and always turns about its own center.
                let target = locksCenterOfMass ? (firstCenter ?? secondCenter) : secondCenter
                bodies.second.entity.transform = OverlayAlignment.transform(moving: secondCenter, onto: target, yaw: yaw)
            }
            if follow, let firstCenter { camera.track(firstCenter, smoothing: 1) }
        case .sideBySide:
            guard let clips, let sideSlots else { return }
            if let secondCenter {
                bodies.second.entity.transform = OverlayAlignment.transform(moving: secondCenter, onto: secondCenter, yaw: yaw)
            }
            // Following, each body stays on its turntable's center; otherwise it
            // moves about it as it was filmed.
            for (content, center, clip) in [(sideSlots.first.content, firstCenter, clips.first),
                                            (sideSlots.second.content, secondCenter, clips.second)] {
                let anchor = follow ? (center ?? Self.floorCenter(clip)) : Self.floorCenter(clip)
                content.position = [-anchor.x, 0, -anchor.z]
            }
            let heights = [firstCenter, secondCenter].compactMap { $0?.y }
            if follow, !heights.isEmpty {
                sideCamera.track([0, heights.reduce(0, +) / Float(heights.count), 0], smoothing: 1)
            }
        }
    }

    /// Writes the sampled pose into `body`, or hides it when there's none —
    /// missing frames hold placeholder data that must never be drawn.
    private func show(_ body: AnimatedBodyMesh, clip: ComparisonMotionClip, sample: MotionSequence.Sample?) -> Bool {
        guard let sample, clip.sequence.frames[sample.index].valid, let pose = clip.pose(sample.index) else {
            body.entity.isEnabled = false
            return false
        }
        body.show(pose, blendingTo: sample.blend > 0 ? clip.pose(sample.next) : nil, amount: sample.blend)
        body.entity.isEnabled = true
        return true
    }

    private func center(of body: AnimatedBodyMesh, in clip: ComparisonMotionClip) -> SIMD3<Float> {
        OverlayAlignment.centerOfMass(positions: body.positions, indices: clip.indices)
    }

    /// Stops both videos without releasing anything, e.g. on a tab switch.
    func pause() {
        playback.pause()
        secondPlayback.pause()
    }

    func teardown() {
        background.forEach { $0.cancel() }
        sideStage?.cancel()
        sideCamera.onTurn = nil
        for (player, token) in timeObservers { player.removeTimeObserver(token) }
        timeObservers = []
        playback.teardown()
        secondPlayback.teardown()
        clips?.first.close()
        clips?.second.close()
        clips = nil
    }
}

/// Abstracts a loaded motion clip so `ComparisonModel` can compare any pair of
/// bundled/local-server clips and signed-in private cloud clips interchangeably.
@MainActor
private final class ComparisonMotionClip {
    let sequence: MotionSequence
    let indices: [UInt32]

    private let motionClip: MotionClip?
    private let privateSource: PrivateMotionAssetSource?
    private var chunks: [Int: [UInt16]] = [:]
    private let chunkForFrame: [Int]
    /// Each frame's center of mass. A frame's pose never changes, so its center
    /// is worked out once rather than integrated over every triangle each tick.
    private var centers: [Int: SIMD3<Float>] = [:]
    private var fillingCenters = false

    init(motionClip: MotionClip) {
        self.motionClip = motionClip
        self.privateSource = nil
        self.sequence = motionClip.sequence
        self.indices = motionClip.indices
        self.chunkForFrame = []
    }

    private init(privateSource: PrivateMotionAssetSource, sequence: MotionSequence,
                 indices: [UInt32], chunkForFrame: [Int], firstChunk: Int, firstValues: [UInt16]) {
        self.motionClip = nil
        self.privateSource = privateSource
        self.sequence = sequence
        self.indices = indices
        self.chunkForFrame = chunkForFrame
        self.chunks[firstChunk] = firstValues
    }

    static func load(privateSource: PrivateMotionAssetSource) async throws -> ComparisonMotionClip {
        let sequence = try await privateSource.sequence()
        let lookup = chunkLookup(for: sequence)
        let first = lookup.first ?? 0
        async let topologyData = privateSource.data(file: sequence.topologyFile)
        async let firstChunkValues = fetchPrivateChunk(first, of: sequence, from: privateSource)

        let indices = BinaryBuffers.array(of: UInt32.self, from: try await topologyData)
        guard indices.count == sequence.faceCount * 3 else {
            throw MeshDecodingError.chunkSizeMismatch(file: sequence.topologyFile,
                                                      expected: sequence.faceCount * 12,
                                                      actual: indices.count * 4)
        }
        return ComparisonMotionClip(privateSource: privateSource, sequence: sequence,
                                    indices: indices, chunkForFrame: lookup,
                                    firstChunk: first, firstValues: try await firstChunkValues)
    }

    func pose(_ frame: Int) -> AnimatedBodyMesh.Pose? {
        if let motionClip { return motionClip.pose(frame) }
        guard chunkForFrame.indices.contains(frame) else { return nil }
        let chunkIndex = chunkForFrame[frame]
        guard let values = chunks[chunkIndex] else { return nil }
        return .init(values: values, offset: (frame - sequence.chunks[chunkIndex].start) * sequence.vertexCount * 3)
    }

    /// The center of mass of the pose drawn for `sample`, blended like the mesh.
    func center(at sample: MotionSequence.Sample) -> SIMD3<Float>? {
        guard let from = center(ofFrame: sample.index) else { return nil }
        guard sample.blend > 0, let to = center(ofFrame: sample.next) else { return from }
        return from + (to - from) * sample.blend
    }

    private func center(ofFrame frame: Int) -> SIMD3<Float>? {
        if let cached = centers[frame] { return cached }
        guard let pose = pose(frame) else { return nil }
        let count = sequence.vertexCount
        guard pose.offset >= 0, pose.offset + count * 3 <= pose.values.count else { return nil }
        let low = sequence.lowerBound, step = sequence.extent / 65535
        let positions = pose.values.withUnsafeBufferPointer { v in
            (0..<count).map { i in
                let o = pose.offset + i * 3
                return low + SIMD3(Float(v[o]), Float(v[o + 1]), Float(v[o + 2])) * step
            }
        }
        let center = OverlayAlignment.centerOfMass(positions: positions, indices: indices)
        centers[frame] = center
        return center
    }

    /// Works out every loaded frame's center off the main thread, so playback
    /// never stops to integrate a mesh. Frames whose chunk hasn't arrived yet
    /// are picked up by a later call.
    func fillCenters() async {
        guard !fillingCenters else { return }
        fillingCenters = true
        defer { fillingCenters = false }
        let jobs: [(frame: Int, values: [UInt16], offset: Int)] = (0..<sequence.frameCount).compactMap { frame in
            guard centers[frame] == nil, sequence.frames[frame].valid, let pose = pose(frame) else { return nil }
            return (frame, pose.values, pose.offset)
        }
        guard !jobs.isEmpty else { return }
        let count = sequence.vertexCount, low = sequence.lowerBound, step = sequence.extent / 65535
        let indices = indices
        let found = await Task.detached(priority: .utility) { () -> [Int: SIMD3<Float>] in
            var found: [Int: SIMD3<Float>] = [:]
            var positions = [SIMD3<Float>](repeating: .zero, count: count)
            for job in jobs {
                if Task.isCancelled { break }
                guard job.offset >= 0, job.offset + count * 3 <= job.values.count else { continue }
                job.values.withUnsafeBufferPointer { v in
                    positions.withUnsafeMutableBufferPointer { p in
                        for i in 0..<count {
                            let o = job.offset + i * 3
                            p[i] = low + SIMD3(Float(v[o]), Float(v[o + 1]), Float(v[o + 2])) * step
                        }
                    }
                }
                found[job.frame] = OverlayAlignment.centerOfMass(positions: positions, indices: indices)
            }
            return found
        }.value
        centers.merge(found) { current, _ in current }
    }

    func loadRemainingChunks(onChunk: @escaping @MainActor () -> Void) async {
        if let motionClip {
            await motionClip.loadRemainingChunks(onChunk: onChunk)
            return
        }
        guard let privateSource else { return }
        let pending = sequence.chunks.indices.filter { chunks[$0] == nil }
        for index in pending {
            if Task.isCancelled { return }
            if let values = try? await Self.fetchPrivateChunk(index, of: sequence, from: privateSource) {
                chunks[index] = values
                onChunk()
            }
        }
    }

    func close() {
        privateSource?.close()
    }

    private static func fetchPrivateChunk(_ index: Int, of sequence: MotionSequence,
                                          from source: PrivateMotionAssetSource) async throws -> [UInt16] {
        let chunk = sequence.chunks[index]
        let compressed = try await source.data(file: chunk.file)
        let expected = chunk.count * sequence.vertexCount * 3 * MemoryLayout<UInt16>.size
        let values = try await Task.detached(priority: .userInitiated) {
            let raw = try Gzip.decompress(compressed, expectedByteCount: expected)
            guard raw.count == expected else {
                throw MeshDecodingError.chunkSizeMismatch(file: chunk.file, expected: expected, actual: raw.count)
            }
            return BinaryBuffers.array(of: UInt16.self, from: raw)
        }.value
        try source.checkSession()
        return values
    }

    private static func chunkLookup(for sequence: MotionSequence) -> [Int] {
        var lookup = Array(repeating: 0, count: sequence.frameCount)
        for (index, chunk) in sequence.chunks.enumerated() {
            let end = Swift.min(chunk.start + chunk.count, sequence.frameCount)
            guard chunk.start >= 0, chunk.start < end else { continue }
            for frame in chunk.start..<end {
                lookup[frame] = index
            }
        }
        return lookup
    }
}
