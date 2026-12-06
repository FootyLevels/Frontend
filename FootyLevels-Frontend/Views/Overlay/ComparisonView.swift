import AVFoundation
import RealityKit
import SwiftUI

private let stageHeight: CGFloat = 380

/// Two clips compared in 3D — A in blue, B in orange — overlaid or side by
/// side, each clip on its own clock with its own play, speed and scrubber.
struct ComparisonView: View {
    let model: ComparisonModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                videos
                PlayBothButton(model: model)
                OverlayTransport(slot: .first, playback: model.playback)
                OverlayTransport(slot: .second, playback: model.secondPlayback)
                ComparisonLayoutSwitch(model: model)
                switch model.layout {
                case .overlay: overlayPanel
                case .sideBySide: sideBySidePanel
                }
                ComparisonControls(model: model)
                Text("The comparison shows where two movements differ. It doesn't score or rank either one.")
                    .font(.geist(.caption2))
                    .foregroundStyle(SL.muted)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(SL.page)
        .slScreen()
        .navigationTitle(model.layout == .overlay ? "Overlay difference" : "Side by side")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await model.load() }
        // A tab switch lands here too; the owner releases the model on close.
        .onDisappear { model.pause() }
    }

    // MARK: - Videos

    private var videos: some View {
        HStack(spacing: 8) {
            videoTile(.first, title: model.firstTitle, playback: model.playback)
            videoTile(.second, title: model.secondTitle, playback: model.secondPlayback)
        }
    }

    private func videoTile(_ slot: OverlaySlot, title: String, playback: PlaybackController) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                OverlaySlotBadge(slot: slot, size: 18)
                Text(title)
                    .font(.geist(.caption2, weight: .semibold))
                    .foregroundStyle(SL.videoText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)

            ZStack {
                SL.videoStage
                VideoSurface(player: playback.player)
            }
            .frame(height: 210)
            .contentShape(Rectangle())
            .onTapGesture { playback.togglePlayback() }
        }
        .slPanel(fill: SL.videoPanel, border: slot.color.opacity(0.7))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Video \(slot.rawValue), \(slot.role): \(title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Plays or pauses video \(slot.rawValue)")
    }

    // MARK: - Stage

    private var overlayPanel: some View {
        VStack(spacing: 0) {
            PanelTopline(icon: "square.2.layers.3d", title: "OVERLAY") {
                StatusDot(text: model.locksCenterOfMass ? "Centers of mass aligned" : "Own positions",
                          ready: model.state == .ready)
            }

            ZStack {
                ModelStageView(root: model.overlayRoot, camera: model.camera)
                OverlayStageOverlays(model: model)
            }
            .frame(height: stageHeight)
            .clipped()

            PresetToolbar(selection: model.angle, enabled: model.state == .ready) { model.show($0) }
        }
        .slPanel()
    }

    /// Both bodies in one scene, apart, turning together in place.
    private var sideBySidePanel: some View {
        VStack(spacing: 0) {
            PanelTopline(icon: "rectangle.split.2x1", title: "SIDE BY SIDE") {
                StatusDot(text: "Same view of both", ready: model.state == .ready)
            }

            ZStack {
                ModelStageView(root: model.sideRoot, camera: model.sideCamera)
                SideStageLabels(model: model)
                if model.sideRoot == nil {
                    StageMessage(message: "", isLoading: true)
                }
            }
            .frame(height: stageHeight)
            .clipped()

            PresetToolbar(selection: model.angle, enabled: model.state == .ready) { model.show($0) }
        }
        .slPanel()
    }
}

// MARK: - Layout switch

/// Overlay · Side by side, styled like the workspace's mode switch.
private struct ComparisonLayoutSwitch: View {
    let model: ComparisonModel

    var body: some View {
        HStack(spacing: 3) {
            ForEach(ComparisonModel.Layout.allCases) { layout in
                let selected = model.layout == layout
                Button {
                    Task { await model.setLayout(layout) }
                } label: {
                    Text(layout.rawValue)
                        .font(.geist(.footnote, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? SL.onGreen : SL.modeText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(selected ? SL.greenActive : .clear, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .slPanel(fill: SL.modeTrack, border: SL.modeBorder, radius: 8)
        .disabled(model.state != .ready)
    }
}

// MARK: - Side-by-side labels

/// A's and B's names under their bodies, with a note when either has no pose.
/// Separate so its updates don't rebuild the RealityView's parent.
private struct SideStageLabels: View {
    let model: ComparisonModel

    var body: some View {
        HStack(alignment: .bottom) {
            label(.first, missing: model.firstMissing)
            Spacer(minLength: 8)
            label(.second, missing: model.secondMissing)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
    }

    private func label(_ slot: OverlaySlot, missing: Bool) -> some View {
        VStack(alignment: slot == .first ? .leading : .trailing, spacing: 4) {
            if missing, model.state == .ready {
                Text("No pose in this frame")
                    .font(.geist(.caption2))
                    .foregroundStyle(SL.noticeText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(SL.noticeFill.opacity(0.95), in: RoundedRectangle(cornerRadius: 5))
            }
            HStack(spacing: 5) {
                OverlaySlotBadge(slot: slot, size: 18)
                Text(slot.role)
                    .font(.geist(.caption2, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(SL.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(SL.toolbar.opacity(0.94), in: Capsule())
            .overlay(Capsule().stroke(SL.modeBorder))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Starts both clips together, or pauses both.
private struct PlayBothButton: View {
    let model: ComparisonModel

    var body: some View {
        let bothPlaying = model.playback.isPlaying && model.secondPlayback.isPlaying
        Button {
            model.toggleBoth()
        } label: {
            Label(bothPlaying ? "Pause both" : "Play both", systemImage: bothPlaying ? "pause.fill" : "play.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.slSecondary)
        .disabled(model.state != .ready)
    }
}

// MARK: - Transport

/// Play, time, speed and a scrubber for A's clock. Separate so its 60 Hz
/// time updates don't rebuild the stage.
private struct OverlayTransport: View {
    let slot: OverlaySlot
    let playback: PlaybackController

    @State private var wasPlaying = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                OverlaySlotBadge(slot: slot, size: 20)
                    .accessibilityHidden(true)
                Button {
                    playback.togglePlayback()
                } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.geist(.title3))
                        .foregroundStyle(SL.videoText)
                        .scaledFrame(width: 28, relativeTo: .title3)
                        .minimumTapArea()
                }
                .accessibilityLabel(playback.isPlaying ? "Pause video \(slot.rawValue)" : "Play video \(slot.rawValue)")

                Text("\(String(format: "%.2f", playback.currentTime))\(Text(String(format: "  / %.2f", playback.duration)).foregroundStyle(SL.videoMuted))")
                    .font(.geist(.caption).monospacedDigit())
                    .foregroundStyle(SL.videoText)

                Spacer()

                Menu {
                    Picker("Video \(slot.rawValue) speed", selection: Binding(get: { playback.speed }, set: { playback.speed = $0 })) {
                        ForEach(PlaybackController.speeds, id: \.self) { speed in
                            Text("\(speed.formatted())× speed").tag(speed)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(playback.speed.formatted())× speed")
                        Image(systemName: "chevron.down").font(.geist(.caption2, weight: .bold)).imageScale(.small)
                    }
                    .font(.geist(.caption2))
                    .foregroundStyle(SL.videoText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(SL.videoTopline, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(SL.videoBorder))
                }
            }

            OverlayScrubber(slot: slot, playback: playback, wasPlaying: $wasPlaying)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .slPanel(fill: SL.videoPanel, border: SL.videoBorder)
    }
}

/// High-contrast dark-panel scrubber so the unfilled track stays clearly visible
/// in both Light and Dark Mode.
private struct OverlayScrubber: View {
    let slot: OverlaySlot
    let playback: PlaybackController
    @Binding var wasPlaying: Bool
    @State private var isScrubbing = false

    var body: some View {
        GeometryReader { geometry in
            let width = Swift.max(geometry.size.width, 1)
            let duration = Swift.max(playback.duration, 0.01)
            let progress = CGFloat(Swift.min(Swift.max(playback.currentTime / duration, 0), 1))
            let knobSize: CGFloat = isScrubbing ? 18 : 14

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(height: 4)
                Capsule()
                    .fill(slot.color)
                    .frame(width: width * progress, height: 4)
                Circle()
                    .fill(SL.knob)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .offset(x: Swift.min(Swift.max(width * progress - knobSize / 2, 0), Swift.max(width - knobSize, 0)))
            }
            .frame(height: 28, alignment: .center)
            .contentShape(Rectangle().inset(by: -8))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isScrubbing {
                            isScrubbing = true
                            wasPlaying = playback.isPlaying
                            playback.pause()
                        }
                        let fraction = Swift.min(Swift.max(value.location.x / width, 0), 1)
                        playback.seek(to: Double(fraction) * duration)
                    }
                    .onEnded { _ in
                        isScrubbing = false
                        if wasPlaying { playback.togglePlayback() }
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Time in video \(slot.rawValue)")
            .accessibilityValue(String(format: "%.2f seconds", playback.currentTime))
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.5 : -0.5
                playback.seek(to: playback.currentTime + step)
            }
        }
        .frame(height: 28)
    }
}

// MARK: - Stage overlays

/// Legend, missing-pose notes, frame label and load states over the stage.
/// Separate so its per-frame updates don't rebuild the RealityView's parent.
private struct OverlayStageOverlays: View {
    let model: ComparisonModel

    var body: some View {
        ZStack {
            switch model.state {
            case .loading(let message):
                StageMessage(message: message, isLoading: true)
            case .failed(let message):
                StageMessage(message: message, isLoading: false)
            case .ready:
                EmptyView()
            }
        }
        // Fill the stage, so the corner overlays sit in its corners rather
        // than around an empty view's zero size.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(OverlaySlot.allCases) { slot in
                    HStack(spacing: 6) {
                        OverlaySlotBadge(slot: slot, size: 16)
                        Text(slot.role)
                        if missing(slot), model.state == .ready {
                            Text("· no pose in this frame").foregroundStyle(SL.noticeText)
                        }
                    }
                }
            }
            .font(.geist(.caption2))
            .foregroundStyle(SL.ink)
            .padding(9)
            .background(SL.toolbar.opacity(0.92), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(SL.modeBorder))
            .padding(12)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomLeading) {
            if model.state == .ready {
                Text(String(format: "A FRAME %03d", model.currentFrame))
                    .font(.geist(.caption2, weight: .medium).monospacedDigit())
                    .tracking(1)
                    .foregroundStyle(SL.muted)
                    .padding(14)
                    .allowsHitTesting(false)
            }
        }
    }

    private func missing(_ slot: OverlaySlot) -> Bool {
        slot == .first ? model.firstMissing : model.secondMissing
    }
}

// MARK: - Alignment controls

/// B's turn for both layouts; transparency and the center-of-mass lock for the
/// overlay.
private struct ComparisonControls: View {
    @Bindable var model: ComparisonModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Eyebrow(text: "ALIGNMENT", color: SL.muted)

            if model.layout == .overlay {
                transparencyRow(.first, value: $model.firstTransparency)
                transparencyRow(.second, value: $model.secondTransparency)

                Divider()
            }

            VStack(alignment: .leading, spacing: 8) {
                row(title: "Turn B", value: "\(Int(model.turn))°")
                HStack(spacing: 10) {
                    // Omit `step: 1` so iOS 26 does not render 361 crowded tick marks
                    // as a stray grey double-track line underneath the slider.
                    Slider(value: Binding(get: { model.turn }, set: { model.turn = $0.rounded() }),
                           in: -180...180) {
                        Text("Turn B")
                    }
                    .accessibilityValue("\(Int(model.turn)) degrees")
                    Button("Match facing") { model.matchFacing() }
                        .buttonStyle(.slSecondary)
                        .disabled(!model.canMatchFacing)
                }
            }

            FlowRow(spacing: 14) {
                if model.layout == .overlay {
                    Toggle("Lock center of mass", isOn: $model.locksCenterOfMass)
                }
                Toggle("Follow", isOn: $model.follow)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .toggleStyle(CheckToggleStyle())
            .font(.geist(.caption))
            .foregroundStyle(SL.muted)
        }
        .tint(SL.tint)
        .disabled(model.state != .ready)
        .padding(16)
        .slPanel()
    }

    private func transparencyRow(_ slot: OverlaySlot, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                OverlaySlotBadge(slot: slot, size: 18)
                row(title: "\(slot.role) transparency", value: "\(Int((value.wrappedValue * 100).rounded()))%")
            }
            Slider(value: value, in: 0...ComparisonModel.maxTransparency) {
                Text("\(slot.role) transparency")
            }
            .tint(slot.color)
            .accessibilityValue("\(Int((value.wrappedValue * 100).rounded())) percent")
        }
    }

    private func row(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.geist(.footnote, weight: .semibold))
                .foregroundStyle(SL.ink)
            Spacer()
            Text(value)
                .font(.geist(.caption).monospacedDigit())
                .foregroundStyle(SL.muted)
        }
    }
}
