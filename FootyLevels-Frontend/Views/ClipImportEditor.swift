import AVFoundation
import AVKit
import SwiftUI

struct ClipImportEditor: View {
    let clip: PendingClip
    let onCancel: () -> Void
    let onSubmit: (String, String, Double, Double) -> Void
    @State private var title = "Practise clip"
    @State private var label = ""
    @State private var start = 0.0
    @State private var end = 1.0
    @State private var player: AVPlayer?
    @State private var videoAspectRatio: CGFloat = 16.0 / 9.0

    private var valid: Bool {
        let count = title.trimmingCharacters(in: .whitespacesAndNewlines).count
        return (1...120).contains(count) && label.count <= 80 && end - start >= ClipTrim.shortest && end - start <= ClipTrim.longest
    }

    var body: some View {
        NavigationStack {
            Form {
                if let player {
                    Section {
                        HStack {
                            Spacer(minLength: 0)
                            VideoPlayer(player: player)
                                .aspectRatio(videoAspectRatio, contentMode: .fit)
                                .frame(maxHeight: 360)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            Spacer(minLength: 0)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    }
                }
                Section("Your clip") {
                    TextField("Title", text: $title).accessibilityIdentifier("clipTitle")
                    TextField("Label (optional)", text: $label)
                    Text("Only the selected video is uploaded. Audio is removed.")
                        .font(.footnote)
                        .foregroundStyle(SL.muted)
                }
                Section("Choose up to 60 seconds") {
                    HStack {
                        Text("Start")
                        Spacer()
                        Text("\(start, specifier: "%.1f") s")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(SL.muted)
                    }
                    if let range = ClipTrim.startRange(duration: clip.duration) {
                        Slider(value: $start, in: range, step: ClipTrim.step)
                            .onChange(of: start) { _, value in
                                end = ClipTrim.end(end, start: value, duration: clip.duration)
                                seekPreview(to: value)
                            }
                    }
                    HStack {
                        Text("End")
                        Spacer()
                        Text("\(end, specifier: "%.1f") s")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(SL.muted)
                    }
                    if let range = ClipTrim.endRange(start: start, duration: clip.duration) {
                        Slider(value: $end, in: range, step: ClipTrim.step)
                            .onChange(of: end) { _, value in
                                seekPreview(to: value)
                            }
                    }
                    Text("\(end - start, specifier: "%.1f") seconds · prepared as a private MP4, maximum 50 MB")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(SL.muted)
                }
                Section {
                    Button {
                        player?.pause()
                        onSubmit(title, label, start, end)
                    } label: {
                        Label("Upload private clip", systemImage: "arrow.up.circle")
                    }
                    .buttonStyle(.slPrimaryWide)
                    .disabled(!valid)
                    .accessibilityIdentifier("submitPrivateClip")
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }
            .scrollContentBackground(.hidden)
            .background(SL.page)
            .slScreen()
            .navigationTitle("Prepare your clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { player?.pause(); onCancel() }
                }
            }
            .task {
                end = min(ClipTrim.longest, clip.duration)
                player = AVPlayer(url: clip.url)
                videoAspectRatio = await loadAspectRatio(for: clip.url)
            }
            .onDisappear { player?.pause() }
        }
        .tint(SL.tint)
    }

    private func seekPreview(to seconds: Double) {
        player?.pause()
        player?.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    private func loadAspectRatio(for url: URL) async -> CGFloat {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let naturalSize = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform) else {
            return 16.0 / 9.0
        }
        let transformed = naturalSize.applying(transform)
        let width = abs(transformed.width)
        let height = abs(transformed.height)
        guard width > 0, height > 0 else { return 16.0 / 9.0 }
        return min(max(width / height, 0.45), 2.2)
    }
}
