import SwiftUI

/// What fills the lesson screen; the other one sits in the corner.
enum LessonMainView {
    case video, body
}

/// The lesson's video and 3D body. One fills the screen and the other sits in the top-right
/// corner; tapping the corner swaps them. The 3D body only takes the part of the screen
/// above the open sheet, so it stays in view while the sheet is up.
struct LessonMediaStage<Model: LessonPlayer>: View {
    let model: Model
    @Binding var main: LessonMainView
    /// How much of the screen's bottom the open sheet covers.
    let covered: CGFloat
    /// Where the content starts, below the status and navigation bars.
    let top: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cornerSize = CGSize(width: 108, height: 160)

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let corner = CGRect(x: size.width - 16 - cornerSize.width, y: top + 8, width: cornerSize.width, height: cornerSize.height)
            let whole = CGRect(origin: .zero, size: size)
            let aboveSheet = CGRect(x: 0, y: 0, width: size.width, height: Swift.max(size.height - covered, cornerSize.height))
            let framing = StageFraming(width: size.width, stageHeight: aboveSheet.height, top: top,
                                       isBodyMain: main == .body, isAboveAngle: model.angle == .above)
            ZStack(alignment: .topLeading) {
                (main == .body ? SL.stage : Color.black)
                video(in: main == .video ? whole : corner, isMain: main == .video)
                    .zIndex(main == .video ? 0 : 1)
                if main == .video {
                    // Subtle dark scrim keeps the status bar and top chrome readable over bright skies.
                    LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.22), .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: size.width, height: top + 56)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(0.5)
                }
                stage(in: main == .body ? aboveSheet : corner, isMain: main == .body)
                    .zIndex(main == .body ? 0 : 1)
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: main)
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: covered)
            .onAppear { apply(framing) }
            .onChange(of: framing) { _, next in apply(next) }
        }
        .ignoresSafeArea()
    }

    private func apply(_ framing: StageFraming) {
        model.camera.distanceMultiplier = framing.distanceMultiplier
        model.camera.verticalTargetOffset = framing.verticalTargetOffset
    }

    private func video(in frame: CGRect, isMain: Bool) -> some View {
        VideoSurface(player: model.playback.player, gravity: .resizeAspectFill)
            .scaleEffect(x: model.mirror ? -1 : 1, y: 1)
            .background(Color.black)
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: isMain ? 0 : 20))
            .overlay { if !isMain { CornerChrome(tag: "Video") } }
            .contentShape(Rectangle())
            .onTapGesture { isMain ? model.togglePlayback() : swap() }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isMain ? "Original video. Tap to play or pause." : "Show the video full screen")
            .offset(x: frame.minX, y: frame.minY)
    }

    private func stage(in frame: CGRect, isMain: Bool) -> some View {
        ZStack {
            ModelStageView(root: model.stageRoot, camera: model.camera)
                .allowsHitTesting(isMain)
            if let message = model.stageMessage {
                StageMessage(message: message.text, isLoading: message.isLoading)
            }
            if !isMain {
                CornerChrome(tag: "3D · \(model.angle.rawValue)")
                Button(action: swap) { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show the 3D body full screen")
            }
        }
        .frame(width: frame.width, height: frame.height)
        .clipShape(RoundedRectangle(cornerRadius: isMain ? 0 : 20))
        .offset(x: frame.minX, y: frame.minY)
    }

    private func swap() {
        main = main == .video ? .body : .video
    }
}

/// Computes camera framing adjustments so the 3D avatar stays centered in the unobstructed band
/// between the navigation chrome (`top`) and the bottom sheet (`aboveSheet.height`).
private struct StageFraming: Equatable {
    let width: CGFloat
    let stageHeight: CGFloat
    let top: CGFloat
    let isBodyMain: Bool
    let isAboveAngle: Bool

    var distanceMultiplier: Float {
        guard isBodyMain, stageHeight > 0 else { return 1 }
        let topClearance = top + 14
        let visibleHeight = Swift.max(stageHeight - topClearance, 120)
        let visibleRatio = Swift.max(0.32, visibleHeight / stageHeight)
        let aspectPenalty = Swift.max(1.0, width / stageHeight)
        let raw = Float((1.0 / visibleRatio) * aspectPenalty * 0.85)
        return Swift.min(Swift.max(raw, 1.0), 1.9)
    }

    var verticalTargetOffset: Float {
        guard isBodyMain, !isAboveAngle, stageHeight > 0 else { return 0 }
        let topClearance = top + 14
        let shiftNDC = Float(topClearance / stageHeight)
        let effectiveDistance = 4.1 * distanceMultiplier
        let aspectPenalty = Float(Swift.max(1.0, width / stageHeight))
        // tan(19 deg) ≈ 0.3443 for the 38° vertical FOV.
        let halfSpan = (effectiveDistance * 0.3443) / aspectPenalty
        return Swift.min(shiftNDC * halfSpan, 0.75)
    }
}

/// The corner tile's border, shadow and label.
private struct CornerChrome: View {
    let tag: String

    var body: some View {
        RoundedRectangle(cornerRadius: 20)
            .stroke(Color.white.opacity(0.4))
            .overlay(alignment: .bottomLeading) {
                Text(tag)
                    .font(.system(.caption2, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(8)
            }
            .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
