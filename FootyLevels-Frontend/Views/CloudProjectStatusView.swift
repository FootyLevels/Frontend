import AVKit
import SwiftUI

/// Owned preparation, durable motion jobs and the existing RealityKit player.
struct CloudProjectStatusView: View {
    @State private var model: CloudProjectViewModel
    @State private var lesson: CloudLessonViewModel
    @State private var startFrame = 0.0
    @State private var length = 30.0
    @State private var selectedMode = "motion"
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    init(project: CloudProject) {
        _model = State(initialValue: CloudProjectViewModel(project: project))
        _lesson = State(initialValue: CloudLessonViewModel(project: project))
    }

    private var hasSyncedMotionVideo: Bool {
        model.motion != nil && model.playback != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard

                if let message = model.errorMessage ?? model.playbackError {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.geist(.body, weight: .semibold))
                            .accessibilityHidden(true)
                        Text(message)
                            .font(.geist(.callout))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(SL.errorText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(SL.errorFill, in: RoundedRectangle(cornerRadius: 12))
                }

                if let message = model.loadingMessage {
                    SLLoadingState(title: message)
                }

                if let prepared = model.preparedPlayback, !hasSyncedMotionVideo {
                    VStack(alignment: .leading, spacing: 12) {
                        Eyebrow(text: "YOUR VIDEO", color: SL.muted)
                        AdaptiveVideoContainer(
                            player: prepared.player,
                            width: model.project.preparedMedia?.width,
                            height: model.project.preparedMedia?.height,
                            maxHeight: 460
                        )
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .slPanel()
                }

                if let motion = model.motion, let playback = model.playback {
                    motionPlayer(motion, playback)
                }

                if let pose = model.pose {
                    posePlayer(pose)
                }

                if model.project.state == "ready", model.project.preparedMedia != nil {
                    lessonPanel
                }

                if let media = model.project.preparedMedia, model.project.state == "ready" {
                    VStack(alignment: .leading, spacing: 14) {
                        Eyebrow(text: "3D RECONSTRUCTION", color: SL.muted)
                        Picker("Generation type", selection: $selectedMode) {
                            Text("Motion clip").tag("motion")
                            Text("Selected pose").tag("pose")
                        }
                        .pickerStyle(.segmented)
                        .disabled(model.isMutating || model.job?.isActive == true)

                        if selectedMode == "motion" {
                            segmentPicker(media)
                        } else if let prepared = model.preparedPlayback {
                            PrivateKeyframePicker(
                                media: media,
                                playback: prepared,
                                canGenerate: model.canGenerate,
                                checkSession: model.checkPlaybackSession,
                                onGenerate: model.generatePose
                            )
                            .id(ObjectIdentifier(prepared))
                            .disabled(model.isMutating || model.job?.isActive == true)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .slPanel()
                }

                if let job = model.job, job.kind != "buildLesson" {
                    VStack(alignment: .leading, spacing: 10) {
                        Eyebrow(text: "GENERATION STATUS", color: SL.muted)
                        HStack(spacing: 10) {
                            if job.isActive { SLActivityIndicator() }
                            Text(job.statusText)
                                .font(.geist(.headline))
                                .foregroundStyle(SL.ink)
                        }
                        if job.isActive {
                            Text("You can leave this screen and return later. Generation continues on the team server.")
                                .font(.geist(.callout))
                                .foregroundStyle(SL.muted)
                            if job.kind != "prepareMedia" {
                                Button("Cancel generation", role: .destructive) { model.cancelGeneration() }
                                    .buttonStyle(.slSecondary)
                                    .tint(SL.errorText)
                                    .foregroundStyle(SL.errorText)
                                    .disabled(model.isMutating)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .slPanel()
                }

                FlowRow(spacing: 10) {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Label("Refresh status", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.slSecondary)
                    .disabled(model.isLoading || model.isMutating)

                    Button {
                        model.reloadPlayback()
                    } label: {
                        Label("Reload playback", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.slSecondary)
                    .disabled(model.isLoading || model.isMutating)
                }

                Text("The included example remains available offline in the library.")
                    .font(.geist(.footnote))
                    .foregroundStyle(SL.muted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .padding(.bottom, 24)
        }
        .clipped()
        .background(SL.page)
        .slScreen()
        .toolbarBackground(SL.page, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(colorScheme, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle("Private project")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.watch() }
        .task { await lesson.watch() }
        .onChange(of: model.project) { _, project in lesson.update(project: project) }
        .sheet(isPresented: $lesson.showingConsent) { LessonConsentSheet { lesson.answerConsent($0) } }
        .onDisappear { model.stop(); lesson.stop() }
        .onChange(of: scenePhase) { _, phase in
            model.isForeground = phase == .active
            if phase != .active { model.playback?.pause(); model.preparedPlayback?.pause() }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: "PRIVATE PROJECT", rule: true)
            Text(model.project.title)
                .font(SL.display(.title2))
                .foregroundStyle(SL.ink)
            if let label = model.project.label, !label.isEmpty {
                Text(label)
                    .font(.geist(.subheadline))
                    .foregroundStyle(SL.muted)
            }
            if let media = model.project.preparedMedia {
                Text("\(String(format: "%.1f s", media.duration)) · \(media.width)×\(media.height) · Private")
                    .font(.geistMono(.caption))
                    .foregroundStyle(SL.muted)
            }
            if model.project.state == "preparing" {
                SLLoadingState(
                    title: "Preparing your video…",
                    detail: "Your upload is complete. Playback and key frames will appear here when ready. You can leave this screen and return later."
                )
            } else {
                StatusDot(
                    text: model.project.statusText,
                    ready: model.project.state == "ready"
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .slPanel()
    }

    @ViewBuilder private var lessonPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(text: "LEARN FROM YOUR VIDEO", color: SL.muted)
            switch lesson.phase {
            case .ready:
                if let entry = lesson.entry {
                    NavigationLink {
                        if let record = lesson.lesson, let client = lesson.client, let store = lesson.store {
                            PackageLessonView(entry: entry, accessory: AnyView(AILessonNotice(lesson: record, client: client, store: store)))
                        } else {
                            PackageLessonView(entry: entry)
                        }
                    } label: {
                        Label("Open lesson", systemImage: "play.rectangle")
                    }
                    .buttonStyle(.slPrimaryWide)
                    Text("\(entry.title) · AI-generated, private to you.")
                        .font(.geist(.footnote))
                        .foregroundStyle(SL.muted)
                }
            case .building(let status):
                LessonBuildProgress(title: status, step: lesson.job?.lessonStep ?? 0,
                                    detail: "A lesson takes a few minutes. You can leave this screen and come back.")
            case .downloading:
                LessonBuildProgress(title: "Downloading your lesson…", step: CloudJob.lessonStepCount, detail: nil)
            case .submitting:
                SLLoadingState(title: "Requesting your lesson…")
            case .idle, .needsConsent, .failed:
                if case .failed(let message) = lesson.phase {
                    Text(message)
                        .font(.geist(.callout))
                        .foregroundStyle(SL.errorText)
                }
                Button { lesson.createLesson() } label: {
                    Label("Create lesson", systemImage: "sparkles")
                }
                .buttonStyle(.slPrimaryWide)
                .disabled(!lesson.canCreate)
                Text("AI watches your clip and writes a Watch, Break it down, Practise and Test lesson with your own 3D motion.")
                    .font(.geist(.footnote))
                    .foregroundStyle(SL.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .slPanel()
    }

    private func posePlayer(_ pose: PoseInspectorModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(text: "YOUR SELECTED 3D POSE", color: SL.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.keyframeIndices, id: \.self) { index in
                        let isSelected = model.selectedKeyframe == index
                        Button("\((Double(index) / 30).formatted(.number.precision(.fractionLength(2)))) s") {
                            model.selectPose(index)
                        }
                        .font(.geistMono(.caption, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .foregroundStyle(isSelected ? SL.presetActiveText : SL.ink)
                        .background(isSelected ? SL.presetActive : SL.raised, in: Capsule())
                        .overlay(Capsule().stroke(isSelected ? SL.presetActiveBorder : SL.cardBorder))
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            ZStack {
                ModelStageView(root: pose.stageRoot, camera: pose.camera)
                    .id(ObjectIdentifier(pose))
                    .accessibilityIdentifier("private-pose-stage")
                    .accessibilityValue(pose.isLoading ? "Loading" : pose.missingPose ? "Missing pose" : pose.stageRoot == nil ? "Unavailable" : "Ready")
                if pose.isLoading { SLLoadingState(title: "Loading selected pose…").padding(20) }
                if pose.missingPose { Text("Player not reconstructed at this moment").font(.geist(.callout)).foregroundStyle(SL.muted) }
                if let error = pose.errorMessage { Text(error).foregroundStyle(SL.errorText).font(.geist(.callout)).padding() }
            }
            .frame(height: 340)
            .background(SL.stage)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(SL.panelBorder))

            if let index = model.selectedKeyframe {
                Text("Source time: \((Double(index) / 30).formatted(.number.precision(.fractionLength(2)))) s")
                    .font(.geistMono(.caption))
                    .foregroundStyle(SL.muted)
            }

            SLCameraPresetBar(
                selected: pose.angle,
                onSelect: { pose.show($0) },
                onReset: { pose.show(.source) }
            )

            FlowRow(spacing: 8) {
                SLToggleChip(
                    title: "Wireframe",
                    systemImage: "square.grid.3x3",
                    isOn: Binding(get: { pose.wireframe }, set: { pose.wireframe = $0 })
                )
                SLToggleChip(
                    title: "Rotate",
                    systemImage: "arrow.triangle.2.circlepath",
                    isOn: Binding(get: { pose.autoRotate }, set: { pose.autoRotate = $0 })
                )
            }

            Text("Selecting a pose pauses the source video at that moment. Drag the model to orbit.")
                .font(.geist(.footnote))
                .foregroundStyle(SL.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .slPanel()
    }

    private func segmentPicker(_ media: CloudPreparedMedia) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Select 1–10 seconds from your video.")
                .font(.geist(.callout))
                .foregroundStyle(SL.muted)

            HStack {
                Text("Start").font(.geist(.callout))
                Spacer()
                Text("\((startFrame / 30).formatted(.number.precision(.fractionLength(2)))) s")
                    .font(.geistMono(.callout))
                    .foregroundStyle(SL.muted)
            }
            if media.frameCount > 30 {
                Slider(value: $startFrame, in: 0...Double(media.frameCount - 30), step: 1)
                    .accessibilityLabel("Motion clip start")
            }

            HStack {
                Text("Length").font(.geist(.callout))
                Spacer()
                Text("\((length / 30).formatted(.number.precision(.fractionLength(2)))) s")
                    .font(.geistMono(.callout))
                    .foregroundStyle(SL.muted)
            }
            let maximum = Double(min(300, media.frameCount - Int(startFrame)))
            if maximum > 30 {
                Slider(value: $length, in: 30...maximum, step: 1)
                    .accessibilityLabel("Motion clip length")
            }

            Button {
                model.preparedPlayback?.pause()
                model.generate(startFrame: Int(startFrame), endFrame: Int(startFrame + length))
            } label: {
                HStack(spacing: 8) {
                    if model.isMutating { SLActivityIndicator(size: 16, color: SL.onGreen) }
                    Label(model.isMutating ? "Submitting…" : "Generate 3D motion", systemImage: "cube")
                }
            }
            .buttonStyle(.slPrimaryWide)
            .disabled(!model.canGenerate)
        }
        .disabled(model.job?.isActive == true || model.isMutating)
        .onChange(of: startFrame) { _, value in
            length = min(length, Double(media.frameCount) - value)
            model.preparedPlayback?.seek(to: value / 30)
        }
        .onChange(of: media.frameCount, initial: true) { _, count in
            startFrame = min(startFrame, Double(max(0, count - 30)))
            length = min(length, Double(min(300, count - Int(startFrame))))
        }
    }

    private func motionPlayer(_ motion: MotionPlayerViewModel, _ playback: PlaybackController) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(text: "YOUR 3D MOTION", color: SL.muted)
            ZStack {
                ModelStageView(root: motion.stageRoot, camera: motion.camera)
                    .id(ObjectIdentifier(motion))
                    .accessibilityIdentifier("private-motion-stage")
                    .accessibilityValue(motion.accessibilityStatus)
                switch motion.state {
                case .loading(let message): SLLoadingState(title: message).padding(20)
                case .failed(let message): Text(message).font(.geist(.callout)).foregroundStyle(SL.errorText).padding()
                case .ready: EmptyView()
                }
            }
            .frame(height: 340)
            .background(SL.stage)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(SL.panelBorder))

            if motion.missingPose {
                Text("Player not reconstructed in this frame")
                    .font(.geist(.callout))
                    .foregroundStyle(SL.noticeText)
            }
            if motion.waitingForChunk {
                Text("Loading this frame’s 3D data…")
                    .font(.geist(.callout))
                    .foregroundStyle(SL.muted)
            }
            if let warning = motion.assetWarning {
                Text(warning)
                    .font(.geist(.callout))
                    .foregroundStyle(SL.errorText)
            }

            Text("Source time: \(motion.sourceTime.formatted(.number.precision(.fractionLength(2)))) s")
                .font(.geistMono(.caption))
                .foregroundStyle(SL.muted)

            SLCameraPresetBar(
                selected: motion.angle,
                onSelect: { motion.show($0) },
                onReset: { motion.show(.source) }
            )

            FlowRow(spacing: 8) {
                SLToggleChip(
                    title: "Follow",
                    systemImage: "location",
                    isOn: Binding(get: { motion.follow }, set: { motion.follow = $0 })
                )
                SLBodyStyleMenu(selection: Binding(get: { motion.bodyStyle }, set: { motion.bodyStyle = $0 }))
            }

            AdaptiveVideoContainer(
                player: playback.player,
                width: model.project.preparedMedia?.width,
                height: model.project.preparedMedia?.height,
                maxHeight: 420
            )

            Picker("Playback speed", selection: Binding(get: { playback.speed }, set: { playback.speed = $0 })) {
                ForEach(PlaybackController.speeds, id: \.self) { speed in
                    Text("\(speed.formatted())×").tag(speed)
                }
            }
            .pickerStyle(.segmented)

            Text("Video and 3D playback stay in sync. Drag the model to orbit.")
                .font(.geist(.footnote))
                .foregroundStyle(SL.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .slPanel()
    }
}

// MARK: - Shared Private & Circle Media Controls

/// Frames a video player to its actual aspect ratio (portrait or landscape) up to `maxHeight`,
/// avoiding giant black pillarboxes around 9:16 portrait clips.
struct AdaptiveVideoContainer: View {
    let player: AVPlayer
    let width: Int?
    let height: Int?
    var maxHeight: CGFloat = 460
    var cornerRadius: CGFloat = 12

    private var aspectRatio: CGFloat {
        guard let width, let height, width > 0, height > 0 else { return 16.0 / 9.0 }
        let ratio = CGFloat(width) / CGFloat(height)
        return min(max(ratio, 0.45), 2.2)
    }

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            VideoPlayer(player: player)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxHeight: maxHeight)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            Spacer(minLength: 0)
        }
    }
}

/// Styled camera angle preset selector with active highlight and reset action.
struct SLCameraPresetBar: View {
    let selected: CameraAngle
    let onSelect: (CameraAngle) -> Void
    let onReset: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CameraAngle.allCases) { angle in
                    let isSelected = selected == angle
                    Button {
                        onSelect(angle)
                    } label: {
                        Text(angle.rawValue)
                            .font(.geist(.caption, weight: .semibold))
                            .foregroundStyle(isSelected ? SL.presetActiveText : SL.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(isSelected ? SL.presetActive : SL.raised, in: Capsule())
                            .overlay(Capsule().stroke(isSelected ? SL.presetActiveBorder : SL.cardBorder))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                Button {
                    onReset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.geist(.subheadline, weight: .semibold))
                        .foregroundStyle(SL.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(SL.raised, in: Circle())
                        .overlay(Circle().stroke(SL.cardBorder))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reset camera")
            }
        }
    }
}

/// Interactive pill toggle that wraps cleanly in a `FlowRow` without truncating labels.
struct SLToggleChip: View {
    let title: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "checkmark.circle.fill" : systemImage)
                    .font(.geist(.caption, weight: .semibold))
                Text(title)
                    .font(.geist(.caption, weight: .semibold))
            }
            .foregroundStyle(isOn ? SL.presetActiveText : SL.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(isOn ? SL.presetActive : SL.raised, in: Capsule())
            .overlay(Capsule().stroke(isOn ? SL.presetActiveBorder : SL.cardBorder))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// The 3D style (Mesh, Dots, Solid) as a chip that opens a menu, beside the toggle chips.
struct SLBodyStyleMenu: View {
    @Binding var selection: BodyStyle

    var body: some View {
        Menu {
            Picker("3D style", selection: $selection) {
                ForEach(BodyStyle.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.3x3")
                    .font(.geist(.caption, weight: .semibold))
                Text(selection.label)
                    .font(.geist(.caption, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.geist(.caption2, weight: .bold))
            }
            .foregroundStyle(SL.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(SL.raised, in: Capsule())
            .overlay(Capsule().stroke(SL.cardBorder))
        }
        .accessibilityLabel("3D style")
        .accessibilityValue(selection.label)
    }
}

/// Stage-based bar for an AI lesson build: one step per worker stage, plus the download.
private struct LessonBuildProgress: View {
    let title: String
    let step: Int
    let detail: String?
    private let total = CloudJob.lessonStepCount

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.geist(.headline)).foregroundStyle(SL.ink)
                Spacer(minLength: 8)
                Text(step == 0 ? "Queued" : "Step \(step) of \(total)")
                    .font(.geistMono(.footnote)).foregroundStyle(SL.muted)
            }
            // Never empty: a queued job still shows a sliver so the bar reads as started.
            ProgressView(value: max(Double(step), 0.25), total: Double(total))
                .tint(SL.tint)
                .animation(.easeOut(duration: 0.4), value: step)
            if let detail {
                Text(detail).font(.geist(.footnote)).foregroundStyle(SL.muted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(step == 0 ? "Queued" : "Step \(step) of \(total)")
    }
}
