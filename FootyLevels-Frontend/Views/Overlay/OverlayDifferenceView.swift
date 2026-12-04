import PhotosUI
import SwiftUI

/// The "Overlay" tab: choose two videos — yours and a reference — build their
/// 3D motion if needed, then open both bodies in one scene.
struct OverlayDifferenceView: View {
    var appState: AppStateViewModel? = nil
    let library: ProjectsListViewModel

    @State private var viewModel = OverlayDifferenceViewModel()
    @State private var cloud = CloudUploadsViewModel()
    @State private var picking: OverlaySlot?
    /// Remembers which slot triggered a cloud import so the newly uploaded clip
    /// lands right in that slot when the upload completes.
    @State private var pendingImportSlot: OverlaySlot?
    /// Owned here rather than by the comparison screen, so switching tabs
    /// only pauses it; it's released when the screen is closed.
    @State private var comparison: ComparisonModel?

    private var hasAccount: Bool { appState?.isLoggedIn == .loggedIn }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    intro

                    if let error = viewModel.errorMessage ?? (hasAccount ? cloud.errorMessage : nil) {
                        Label {
                            Text(error)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "exclamationmark.circle.fill")
                        }
                        .font(.system(.footnote))
                        .foregroundStyle(SL.errorText)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(SL.errorFill, in: RoundedRectangle(cornerRadius: 9))
                    }

                    VStack(spacing: 12) {
                        ForEach(OverlaySlot.allCases) { slot in
                            let selection = viewModel.selection(in: slot)
                            OverlaySlotCard(slot: slot,
                                            selection: selection,
                                            isStarting: viewModel.startingId != nil
                                                && viewModel.startingId == selection?.id,
                                            canBuild: viewModel.canBuildMotion(in: slot),
                                            onChoose: { picking = slot },
                                            onBuild: { Task { await viewModel.buildMotion(for: slot) } })
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Button(action: openComparison) {
                            Label("Compare in 3D", systemImage: "square.2.layers.3d")
                        }
                        .buttonStyle(.slPrimaryWide)
                        .disabled(!viewModel.canCompare)

                        Text(comparisonGuidance)
                            .font(.system(.footnote))
                            .lineSpacing(3)
                            .foregroundStyle(SL.panelToplineText)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .background(SL.page)
            .slScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    BrandMark(size: 20)
                }
                if hasAccount, let appState {
                    ToolbarItem(placement: .topBarTrailing) {
                        ProfileButton.toolbar(user: appState.currentUser)
                    }
                }
            }
            .navigationDestination(isPresented: isComparing) {
                if let comparison {
                    ComparisonView(model: comparison)
                }
            }
            .sheet(item: $picking) { slot in
                OverlayVideoPicker(hasAccount: hasAccount,
                                   library: library,
                                   cloud: cloud,
                                   viewModel: viewModel,
                                   slot: slot,
                                   onPickLocal: { project in
                                       viewModel.choose(project, for: slot)
                                   },
                                   onPickCloud: { project in
                                       viewModel.chooseCloud(project, for: slot)
                                   },
                                   onImportCloud: { item in
                                       pendingImportSlot = slot
                                       cloud.importGallery(item)
                                   })
            }
            .sheet(item: Binding(get: { cloud.pending }, set: {
                if $0 == nil {
                    cloud.cancelEditor()
                    pendingImportSlot = nil
                }
            })) { clip in
                ClipImportEditor(clip: clip, onCancel: {
                    cloud.cancelEditor()
                    pendingImportSlot = nil
                }) { title, label, start, end in
                    cloud.submit(title: title, label: label, start: start, end: end)
                }
            }
            .overlay { uploadOverlay }
            .task(id: hasAccount) {
                if hasAccount {
                    if !cloud.isConfigured { cloud.configure() }
                    await cloud.refresh()
                } else if library.isConfigured, library.health == nil {
                    await library.refresh()
                }
            }
            .onChange(of: cloud.projects.first?.id) { _, newId in
                guard let slot = pendingImportSlot, let newId,
                      let uploaded = cloud.projects.first(where: { $0.id == newId }) else { return }
                pendingImportSlot = nil
                viewModel.chooseCloud(uploaded, for: slot)
            }
            .task(id: viewModel.pollKey) { await viewModel.pollWhileBuilding() }
        }
        .tint(SL.tint)
    }

    @ViewBuilder
    private var uploadOverlay: some View {
        if hasAccount, let phase = cloud.phase {
            VStack(spacing: 18) {
                SLActivityIndicator(size: 28)
                Text(phase).font(.headline).multilineTextAlignment(.center)
                if let progress = cloud.progress {
                    ProgressView(value: progress).tint(SL.tint)
                    Text("\(Int(progress * 100))%").font(.subheadline.monospacedDigit())
                }
                if cloud.progress != nil {
                    Text("Your draft is saved. You can pause this upload and resume it later.")
                        .font(.footnote).foregroundStyle(SL.muted).multilineTextAlignment(.center)
                    Button("Pause upload") { cloud.pause() }.buttonStyle(.slSecondary)
                } else {
                    Text("Please keep the app open while this step completes.")
                        .font(.footnote).foregroundStyle(SL.muted).multilineTextAlignment(.center)
                }
            }
            .padding(24).frame(maxWidth: 300).slPanel(fill: SL.header, radius: 20)
            .shadow(color: SL.green.opacity(0.16), radius: 24, y: 8)
        } else {
            UploadProgressOverlay(phase: library.uploadPhase)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            Eyebrow(text: "COMPARE YOUR MOVEMENT", rule: true)
            Text("Two attempts.\n\(Text("See what changes.").foregroundStyle(SL.headlineSoft))")
                .font(SL.display(.largeTitle))
                .tracking(-1.4)
                .foregroundStyle(SL.ink)
            Text("Choose your attempt and a reference. See their 3D movements together, then explore where they differ.")
                .font(.system(.subheadline))
                .lineSpacing(4)
                .foregroundStyle(SL.panelToplineText)
        }
        .padding(.top, 12)
    }

    private var isComparing: Binding<Bool> {
        Binding(get: { comparison != nil }, set: { if !$0 { closeComparison() } })
    }

    private var comparisonGuidance: String {
        if viewModel.canCompare {
            return "Both videos are ready. Start with the bodies overlaid, or switch to side by side in the comparison."
        }
        let missing = OverlaySlot.allCases.filter { viewModel.selection(in: $0) == nil }
        if missing.count == 2 {
            return "Choose a video for A and B to get started. You can use the same video in both slots."
        }
        if let slot = missing.first {
            return "Choose video \(slot.rawValue) next, then prepare any 3D motion that is missing."
        }
        if viewModel.startingId != nil || OverlaySlot.allCases.contains(where: { viewModel.selection(in: $0)?.isBusy == true }) {
            return "Preparing 3D motion. Your comparison will be ready when both videos finish."
        }
        return "Build the missing 3D motion above to open your comparison."
    }

    private func openComparison() {
        guard let first = viewModel.selection(in: .first), let second = viewModel.selection(in: .second) else { return }
        do {
            comparison = try ComparisonModel(first: first, second: second)
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func closeComparison() {
        comparison?.teardown()
        comparison = nil
    }
}

extension OverlaySlot {
    var color: Color { Color(uiColor: self == .first ? SL.overlayFirst : SL.overlaySecond) }
}

/// The lettered swatch that ties a video to its body in the scene.
struct OverlaySlotBadge: View {
    let slot: OverlaySlot
    @ScaledMetric private var scaledSize: CGFloat

    init(slot: OverlaySlot, size: CGFloat = 30) {
        self.slot = slot
        _scaledSize = ScaledMetric(wrappedValue: size, relativeTo: size >= 24 ? .subheadline : .caption2)
    }

    var body: some View {
        Text(slot.rawValue)
            .font(.system(size: scaledSize * 0.43, weight: .bold))
            .foregroundStyle(slot == .first ? Color.white : SL.videoStage)
            .frame(width: scaledSize, height: scaledSize)
            .background(slot.color, in: Circle())
            .accessibilityHidden(true)
    }
}

// MARK: - Slot card

private struct OverlaySlotCard: View {
    let slot: OverlaySlot
    let selection: OverlaySelection?
    let isStarting: Bool
    let canBuild: Bool
    let onChoose: () -> Void
    let onBuild: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                OverlaySlotBadge(slot: slot)
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow(text: "\(slot.rawValue) · \(slot.role.uppercased())", color: SL.panelToplineText)
                    Text(selection?.title ?? (slot == .first ? "Your attempt" : "Reference video"))
                        .font(SL.display(.body))
                        .tracking(-0.5)
                        .foregroundStyle(SL.ink)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Button(selection == nil ? "Choose" : "Change", action: onChoose)
                    .buttonStyle(.slSecondary)
                    .accessibilityLabel(selection == nil ? "Choose video \(slot.rawValue)" : "Change video \(slot.rawValue)")
            }

            if let selection {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 8) {
                        if isStarting || selection.isBusy {
                            SLActivityIndicator(size: 16)
                        } else {
                            Image(systemName: selection.isPlayable ? "checkmark.circle.fill" : "circle.dashed")
                                .foregroundStyle(selection.isPlayable ? SL.readyDot : SL.panelToplineText)
                                .accessibilityHidden(true)
                        }
                        Text(isStarting ? "Starting 3D motion…" : selection.statusText)
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(selection.isFailed ? SL.errorText : SL.panelToplineText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if isStarting || selection.isBusy {
                        Text("Your video stays selected while its 3D motion is prepared.")
                            .font(.system(.caption))
                            .foregroundStyle(SL.panelToplineText)
                    } else if canBuild {
                        Button(action: onBuild) {
                            Label(selection.isFailed ? "Try 3D motion again" : "Build 3D motion", systemImage: "waveform.path.ecg")
                        }
                        .buttonStyle(.slPrimary)
                    }
                }
            } else {
                Text("Choose a video from your library or import a new attempt.")
                    .font(.system(.footnote))
                    .foregroundStyle(SL.panelToplineText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .slPanel(fill: SL.card, border: SL.cardBorder, radius: 9)
    }
}

// MARK: - Picker

/// Every video in the library, plus importing a new one straight into a slot.
private struct OverlayVideoPicker: View {
    let hasAccount: Bool
    let library: ProjectsListViewModel
    let cloud: CloudUploadsViewModel
    let viewModel: OverlayDifferenceViewModel
    let slot: OverlaySlot
    let onPickLocal: (SkillLabProject) -> Void
    let onPickCloud: (CloudProject) -> Void
    let onImportCloud: (PhotosPickerItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pickedVideo: PhotosPickerItem?

    private var localVideos: [SkillLabProject] {
        [BundledSample.project].compactMap { $0 } + library.projects.filter { !BundledSample.isSample($0.id) }
    }

    private var cloudVideos: [CloudProject] {
        cloud.projects.filter { project in
            !cloud.drafts.contains(where: { $0.projectId == project.id })
        }
    }

    private var canImport: Bool {
        if hasAccount {
            return cloud.isConfigured && !cloud.isBusy && !cloud.isLoading && cloud.pending == nil
        }
        return library.uploadPhase == nil && library.health != nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PhotosPicker(selection: $pickedVideo, matching: .videos) {
                        Label("Import a new video", systemImage: "plus")
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(canImport ? SL.green : SL.muted)
                    }
                    .disabled(!canImport)
                    .listRowBackground(SL.card)
                } footer: {
                    if let footerText = importFooter {
                        Text(footerText)
                            .foregroundStyle(SL.panelToplineText)
                    }
                }

                if hasAccount {
                    cloudSections
                } else {
                    localSection
                }
            }
            .scrollContentBackground(.hidden)
            .background(SL.page)
            .slScreen()
            .navigationTitle("Video \(slot.rawValue) · \(slot.role)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                if hasAccount {
                    if !cloud.isConfigured { cloud.configure() }
                    if cloud.projects.isEmpty { await cloud.refresh() }
                    await viewModel.inspectCloudProjects(cloudVideos)
                }
            }
            .refreshable {
                if hasAccount {
                    await cloud.refresh()
                    await viewModel.inspectCloudProjects(cloudVideos)
                } else {
                    await library.refresh()
                }
            }
            .onChange(of: pickedVideo) { _, item in
                guard let item else { return }
                pickedVideo = nil
                dismiss()
                if hasAccount {
                    onImportCloud(item)
                } else {
                    // Keeps running after the sheet closes; the tab shows progress.
                    Task {
                        if let id = await library.upload(item),
                           let project = library.projects.first(where: { $0.id == id }) {
                            onPickLocal(project)
                        }
                    }
                }
            }
        }
        .tint(SL.tint)
    }

    private var importFooter: String? {
        if hasAccount {
            if ApplicationEnvironment.apiBaseURL == nil {
                return "Private uploads need the account API connection. The included example works offline."
            }
            if let error = cloud.errorMessage {
                return error
            }
            return "Import a clip into your private library, or choose one below to compare."
        }
        if library.health == nil, !library.isLoading {
            return "Connect to the server on the Videos tab to import. The included example works offline."
        }
        return nil
    }

    @ViewBuilder
    private var cloudSections: some View {
        Section("Your private videos") {
            if cloud.isLoading && cloudVideos.isEmpty {
                SLLoadingState(title: "Loading your videos",
                               detail: BundledSample.project == nil ? nil : "You can choose the included example while your videos load.")
                    .listRowBackground(SL.card)
            } else if cloudVideos.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("No private videos yet", systemImage: "video")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(SL.ink)
                    Text(canImport ? "Import a clip above to choose your first attempt." : "Sign in and connect to your account server to import clips.")
                        .font(.system(.footnote))
                        .foregroundStyle(SL.panelToplineText)
                }
                .padding(.vertical, 8)
                .listRowBackground(SL.card)
            } else {
                ForEach(cloudVideos) { project in
                    Button {
                        onPickCloud(project)
                        dismiss()
                    } label: {
                        OverlayCloudVideoRow(project: project,
                                             status: viewModel.cloudStatuses[project.id])
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(SL.card)
                }
            }
        }

        if let sample = BundledSample.project {
            Section("Included example") {
                Button {
                    onPickLocal(sample)
                    dismiss()
                } label: {
                    OverlayVideoRow(project: sample)
                }
                .buttonStyle(.plain)
                .listRowBackground(SL.card)
            }
        }
    }

    @ViewBuilder
    private var localSection: some View {
        Section("Your videos") {
            if library.isLoading {
                SLLoadingState(title: "Loading your library",
                               detail: BundledSample.project == nil ? nil : "You can choose the included example while your videos load.")
                    .listRowBackground(SL.card)
            } else if localVideos.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("No videos yet", systemImage: "video")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(SL.ink)
                    Text(canImport ? "Import a clip above to choose your first attempt." : "Connect on the Videos tab to import your first clip.")
                        .font(.system(.footnote))
                        .foregroundStyle(SL.panelToplineText)
                }
                .padding(.vertical, 8)
                .listRowBackground(SL.card)
            }
            ForEach(localVideos) { project in
                Button {
                    onPickLocal(project)
                    dismiss()
                } label: {
                    OverlayVideoRow(project: project)
                }
                .buttonStyle(.plain)
                .listRowBackground(SL.card)
            }
        }
    }
}

private struct OverlayCloudVideoRow: View {
    let project: CloudProject
    let status: OverlaySelection.CloudMotionStatus?

    private var subtitle: String {
        var parts: [String] = []
        if let media = project.preparedMedia {
            parts.append(String(format: "%.1f SEC", media.duration))
        } else {
            parts.append(project.statusText.uppercased())
        }
        if let label = project.label, !label.isEmpty {
            parts.append(label.uppercased())
        }
        return parts.joined(separator: "  ·  ")
    }

    private var isBusy: Bool {
        if let status {
            switch status {
            case .checking, .building, .preparing: return true
            default: return false
            }
        }
        return project.state == "preparing" || project.activeJobId != nil
    }

    private var badgeText: String {
        if let status {
            switch status {
            case .ready: return "3D ready"
            case .building: return "Building 3D"
            case .preparing: return "Preparing"
            case .checking: return "Checking"
            case .needsBuild: return "Needs 3D"
            case .failed: return "Needs attention"
            }
        }
        if project.state == "preparing" { return "Preparing" }
        if project.activeJobId != nil { return "Building 3D" }
        if project.latestReconstructionId != nil { return "Checking" }
        return project.state == "ready" ? "Needs 3D" : project.statusText
    }

    private var badgeIsReady: Bool {
        if case .ready = status { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(SL.ink)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.system(.caption2, weight: .medium))
                    .tracking(1)
                    .foregroundStyle(SL.panelToplineText)
            }
            Spacer()
            HStack(spacing: 6) {
                if isBusy {
                    SLActivityIndicator(size: 12)
                }
                Text(badgeText)
                    .font(.system(.caption2, weight: .semibold))
                    .foregroundStyle(badgeIsReady ? SL.presetActiveText : SL.muted)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(badgeIsReady ? SL.iconTile : SL.modeTrack, in: Capsule())
        }
        .contentShape(Rectangle())
    }
}

private struct OverlayVideoRow: View {
    let project: SkillLabProject

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(project.title)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundStyle(SL.ink)
                    .lineLimit(2)
                Text(String(format: "%.1f SEC", project.video.duration)
                     + (BundledSample.isSample(project.id) ? "  ·  INCLUDED EXAMPLE" : ""))
                    .font(.system(.caption2, weight: .medium))
                    .tracking(1)
                    .foregroundStyle(SL.panelToplineText)
            }
            Spacer()
            HStack(spacing: 6) {
                if project.isBusy {
                    SLActivityIndicator(size: 12)
                }
                Text(project.motion?.isPlayable == true ? "3D ready" : (project.isBusy ? "Preparing" : "Needs 3D"))
                    .font(.system(.caption2, weight: .semibold))
                    .foregroundStyle(SL.presetActiveText)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(SL.iconTile, in: Capsule())
        }
        .contentShape(Rectangle())
    }
}
