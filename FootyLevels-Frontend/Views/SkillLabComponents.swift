import RealityKit
import SwiftUI
import UIKit

/// A small indeterminate animation. Reduced Motion uses a static waiting symbol.
struct SLActivityIndicator: View {
    var size: CGFloat = 18
    var color: Color = SL.green
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotating = false

    var body: some View {
        Group {
            if reduceMotion {
                Image(systemName: "hourglass")
                    .font(.geist(size: size * 0.8, weight: .medium))
            } else {
                ZStack {
                    Circle().stroke(color.opacity(0.16), lineWidth: 2)
                    Circle().trim(from: 0.08, to: 0.75)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(rotating ? 360 : 0))
                        .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: rotating)
                }
                .onAppear { rotating = true }
                .onDisappear { rotating = false }
            }
        }
        .foregroundStyle(color)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Honest waiting feedback for requests without a measurable progress value.
struct SLLoadingState: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SLActivityIndicator(size: 22)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.geist(.subheadline, weight: .semibold)).foregroundStyle(SL.ink)
                if let detail {
                    Text(detail).font(.geist(.footnote)).foregroundStyle(SL.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .slPanel(fill: SL.iconTile)
        .accessibilityElement(children: .combine)
    }
}

/// Hosts a prepared stage with an app-driven orbit camera.
///
/// The root is attached once and then left alone: animation writes straight
/// into the body's vertex buffer and toggles flip `isEnabled`, so nothing
/// forces SwiftUI to rebuild the scene per frame. Drag orbits, pinch zooms.
struct ModelStageView: View {
    let root: Entity?
    let camera: OrbitCamera
    /// When true, single-finger vertical drags yield to an enclosing `ScrollView`
    /// while horizontal drags, two-finger drags and pinches still orbit/zoom.
    /// When `nil` (default), yields automatically whenever embedded in a `ScrollView`.
    var allowsVerticalScroll: Bool? = nil
    /// Called after a drag or pinch moved the camera, e.g. to move a linked one.
    var onCameraChange: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let activeScheme = colorScheme
        RealityView { content in
            content.camera = .virtual
            let anchor = Entity()
            anchor.name = "stage-anchor"
            content.add(anchor)
            content.add(camera.entity)
            content.add(StageBuilder.makeKeyLight())
            camera.attach(to: content)
        } update: { content in
            StageBuilder.currentColorScheme = activeScheme
            guard let anchor = content.entities.first(where: { $0.name == "stage-anchor" }) else { return }
            if let root {
                if root.parent !== anchor {
                    anchor.children.removeAll()
                    anchor.addChild(root)
                }
                StageBuilder.refreshAppearance(of: root, for: activeScheme)
            } else if !anchor.children.isEmpty {
                anchor.children.removeAll()
            }
        }
        .background(SL.stage)
        .overlay {
            StageGestureOverlay(camera: camera,
                                allowsVerticalScroll: allowsVerticalScroll,
                                onCameraChange: onCameraChange)
        }
        .onChange(of: colorScheme, initial: true) { _, scheme in
            StageBuilder.currentColorScheme = scheme
            if let root {
                StageBuilder.refreshAppearance(of: root, for: scheme)
            }
        }
        .task(id: colorScheme) {
            StageBuilder.currentColorScheme = colorScheme
            if let root {
                StageBuilder.refreshAppearance(of: root, for: colorScheme)
                try? await Task.sleep(for: .milliseconds(60))
                if !Task.isCancelled {
                    StageBuilder.refreshAppearance(of: root, for: colorScheme)
                }
            }
        }
        .accessibilityLabel("3D view. Drag to orbit, pinch to zoom.")
    }
}

/// UIKit gesture overlay for `ModelStageView` so embedded 3D stages inside a
/// `ScrollView` yield vertical swipes to page scrolling while keeping horizontal
/// orbit, two-finger orbit and pinch-to-zoom smooth.
private struct StageGestureOverlay: UIViewRepresentable {
    let camera: OrbitCamera
    let allowsVerticalScroll: Bool?
    let onCameraChange: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(camera: camera, allowsVerticalScroll: allowsVerticalScroll, onCameraChange: onCameraChange)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.cancelsTouchesInView = false
        pinch.delegate = context.coordinator

        context.coordinator.pan = pan
        context.coordinator.pinch = pinch
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.camera = camera
        context.coordinator.allowsVerticalScroll = allowsVerticalScroll
        context.coordinator.onCameraChange = onCameraChange
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var camera: OrbitCamera
        var allowsVerticalScroll: Bool?
        var onCameraChange: (() -> Void)?
        weak var pan: UIPanGestureRecognizer?
        weak var pinch: UIPinchGestureRecognizer?

        private var dragStart: (yaw: Float, pitch: Float)?
        private var zoomStart: Float?

        init(camera: OrbitCamera, allowsVerticalScroll: Bool?, onCameraChange: (() -> Void)?) {
            self.camera = camera
            self.allowsVerticalScroll = allowsVerticalScroll
            self.onCameraChange = onCameraChange
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pan, let pan else { return true }
            if pan.numberOfTouches == 1, shouldYieldVerticalScroll(for: gestureRecognizer.view) {
                let velocity = pan.velocity(in: gestureRecognizer.view)
                if abs(velocity.y) > abs(velocity.x) * 1.1 {
                    return false
                }
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            (gestureRecognizer === pan && otherGestureRecognizer === pinch)
                || (gestureRecognizer === pinch && otherGestureRecognizer === pan)
        }

        private func shouldYieldVerticalScroll(for view: UIView?) -> Bool {
            if let allowsVerticalScroll { return allowsVerticalScroll }
            var ancestor = view?.superview
            while let current = ancestor {
                if let scroll = current as? UIScrollView, scroll.isScrollEnabled {
                    return true
                }
                ancestor = current.superview
            }
            return false
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            MainActor.assumeIsolated {
                switch recognizer.state {
                case .began:
                    dragStart = camera.orientation
                case .changed:
                    let start = dragStart ?? camera.orientation
                    dragStart = start
                    let translation = recognizer.translation(in: recognizer.view)
                    camera.orbit(from: start, translation: CGSize(width: translation.x, height: translation.y))
                    onCameraChange?()
                case .ended, .cancelled, .failed:
                    dragStart = nil
                default:
                    break
                }
            }
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            MainActor.assumeIsolated {
                switch recognizer.state {
                case .began:
                    zoomStart = camera.currentDistance
                case .changed:
                    let start = zoomStart ?? camera.currentDistance
                    zoomStart = start
                    camera.zoom(from: start, magnification: recognizer.scale)
                    onCameraChange?()
                case .ended, .cancelled, .failed:
                    zoomStart = nil
                default:
                    break
                }
            }
        }
    }
}

/// Compact colour-coded status for frames and jobs.
struct StatusBadge: View {
    let status: String

    var body: some View {
        Text(label)
            .font(.geist(.caption2, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var label: String {
        switch status {
        case "ready", "complete": return "Ready"
        case "partial": return "Partial"
        case "running": return "Running"
        case "queued": return "Queued"
        case "failed": return "Failed"
        case "interrupted": return "Interrupted"
        default: return "Pending"
        }
    }

    private var color: Color {
        switch status {
        case "ready", "complete": return SL.good
        case "partial", "interrupted": return SL.fair
        case "running", "queued": return SL.link
        case "failed": return SL.errorText
        default: return SL.muted
        }
    }
}

/// Shows loading and failure states over a stage.
struct StageStatusOverlay: View {
    let message: String
    var isError = false

    var body: some View {
        VStack(spacing: 12) {
            if isError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.geist(.largeTitle))
                    .foregroundStyle(SL.errorText)
            } else {
                SLActivityIndicator(size: 28)
            }
            Text(message)
                .font(.geist(.subheadline))
                .foregroundStyle(SL.muted)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension Double {
    /// `m:ss.s` for timestamps inside a clip.
    var clipTimestamp: String {
        let minutes = Int(self) / 60
        let seconds = self - Double(minutes * 60)
        return String(format: "%d:%04.1f", minutes, seconds)
    }
}
