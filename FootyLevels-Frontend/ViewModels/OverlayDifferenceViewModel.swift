import Foundation
import Observation

/// The two sides of an overlay: A is the person's own attempt, B the one it's
/// compared against.
enum OverlaySlot: String, CaseIterable, Identifiable {
    case first = "A"
    case second = "B"

    var id: String { rawValue }

    var role: String {
        switch self {
        case .first: return "You"
        case .second: return "Reference"
        }
    }
}

/// One video chosen for an overlay slot: either a bundled/local-server project
/// or a signed-in user's private cloud project.
enum OverlaySelection: Equatable {
    case local(SkillLabProject)
    case cloud(CloudProject, motionStatus: CloudMotionStatus)

    enum CloudMotionStatus: Equatable {
        case checking
        case ready(reconstructionId: String)
        case building(String)
        case preparing
        case needsBuild
        case failed(String?)
    }

    static func == (lhs: OverlaySelection, rhs: OverlaySelection) -> Bool {
        switch (lhs, rhs) {
        case (.local(let a), .local(let b)):
            return a.id == b.id && a.title == b.title && a.isBusy == b.isBusy
                && a.motion?.status == b.motion?.status && a.motion?.sequenceUrl == b.motion?.sequenceUrl
        case (.cloud(let a, let aStatus), .cloud(let b, let bStatus)):
            return a == b && aStatus == bStatus
        default:
            return false
        }
    }

    var id: String {
        switch self {
        case .local(let project): return project.id
        case .cloud(let project, _): return project.id
        }
    }

    var title: String {
        switch self {
        case .local(let project): return project.title
        case .cloud(let project, _): return project.title
        }
    }

    var isPlayable: Bool {
        switch self {
        case .local(let project):
            return project.motion?.isPlayable == true
        case .cloud(_, let status):
            if case .ready = status { return true }
            return false
        }
    }

    var isBusy: Bool {
        switch self {
        case .local(let project):
            return project.isBusy
        case .cloud(_, let status):
            switch status {
            case .checking, .building, .preparing: return true
            default: return false
            }
        }
    }

    var isFailed: Bool {
        switch self {
        case .local(let project):
            return project.motion?.status == "failed"
        case .cloud(_, let status):
            if case .failed = status { return true }
            return false
        }
    }

    var statusText: String {
        switch self {
        case .local(let project):
            guard let motion = project.motion else {
                return project.isBusy ? "Preparing 3D…" : "3D motion needs to be built"
            }
            switch motion.status {
            case "complete": return "3D motion ready"
            case "partial": return "3D motion ready · some frames missing"
            case "queued": return "3D motion is queued"
            case "running": return "Building 3D motion…"
            case "failed": return motion.error ?? "3D motion failed"
            default: return "3D motion \(motion.status)"
            }
        case .cloud(let project, let status):
            switch status {
            case .checking: return "Checking 3D motion…"
            case .ready: return "3D motion ready"
            case .building(let stage): return stage.isEmpty ? "Building 3D motion…" : stage
            case .preparing: return "Preparing your video…"
            case .needsBuild:
                return project.state == "ready" ? "3D motion needs to be built" : project.statusText
            case .failed(let message):
                return message ?? "3D motion failed"
            }
        }
    }
}

/// The "Overlay" tab's setup: which two videos to compare, and getting each
/// one's 3D motion built so the comparison can open.
@MainActor
@Observable
final class OverlayDifferenceViewModel {
    typealias Slot = OverlaySlot

    private(set) var chosen: [Slot: SkillLabProject] = [:]
    private(set) var selections: [Slot: OverlaySelection] = [:]
    /// Cached motion readiness for signed-in cloud projects, keyed by project id.
    private(set) var cloudStatuses: [String: OverlaySelection.CloudMotionStatus] = [:]
    /// The project whose motion build is being requested.
    var startingId: String?
    var errorMessage: String?

    func project(in slot: Slot) -> SkillLabProject? { chosen[slot] }

    func selection(in slot: Slot) -> OverlaySelection? { selections[slot] }

    /// The same video may fill both slots — comparing two attempts within
    /// one clip is a fair use.
    func choose(_ project: SkillLabProject, for slot: Slot) {
        chosen[slot] = project
        selections[slot] = .local(project)
        errorMessage = nil
    }

    /// Selects a signed-in user's private cloud video and inspects whether its
    /// 3D motion is already ready or needs to be built.
    func chooseCloud(_ project: CloudProject, for slot: Slot) {
        chosen[slot] = nil
        let initial = cloudStatuses[project.id] ?? Self.initialCloudStatus(for: project)
        selections[slot] = .cloud(project, motionStatus: initial)
        errorMessage = nil
        if case .checking = initial {
            Task { await refreshCloudStatus(for: project) }
        } else if project.latestReconstructionId != nil || project.activeJobId != nil || project.state == "preparing" {
            Task { await refreshCloudStatus(for: project) }
        }
    }

    /// Probes cloud projects shown in the picker so each row displays an accurate
    /// "3D ready" vs "Needs 3D" vs "Building 3D" badge.
    func inspectCloudProjects(_ projects: [CloudProject]) async {
        guard let client = try? makeCloudClient() else { return }
        for project in projects {
            if project.state == "preparing" {
                cloudStatuses[project.id] = .preparing
                continue
            }
            if project.state != "ready" {
                cloudStatuses[project.id] = .failed(project.statusText)
                continue
            }
            if project.activeJobId == nil && project.latestReconstructionId == nil {
                cloudStatuses[project.id] = .needsBuild
                continue
            }
            let status = await resolveCloudStatus(for: project, using: client)
            cloudStatuses[project.id] = status
            replaceCloud(project, status: status)
        }
    }

    var canCompare: Bool {
        Slot.allCases.allSatisfy { selections[$0]?.isPlayable == true }
    }

    /// Whether to offer "Build 3D motion" for a chosen local/server video.
    func canBuildMotion(_ project: SkillLabProject) -> Bool {
        startingId == nil && !BundledSample.isSample(project.id) && !project.isBusy
            && project.motion?.isPlayable != true
    }

    /// Whether to offer "Build 3D motion" for whatever is currently in `slot`.
    func canBuildMotion(in slot: Slot) -> Bool {
        guard let selection = selections[slot] else { return false }
        switch selection {
        case .local(let project):
            return canBuildMotion(project)
        case .cloud(let project, let status):
            guard startingId == nil, project.state == "ready",
                  let media = project.preparedMedia, media.frameCount >= 30 else { return false }
            switch status {
            case .needsBuild, .failed: return true
            case .checking, .ready, .building, .preparing: return false
            }
        }
    }

    func buildMotion(for slot: Slot) async {
        guard let selection = selections[slot], canBuildMotion(in: slot) else { return }
        switch selection {
        case .local(let project):
            startingId = project.id
            errorMessage = nil
            defer { startingId = nil }
            do {
                try await SkillLabClient.shared.startMotion(projectId: project.id)
                replaceLocal(try await SkillLabClient.shared.project(id: project.id))
            } catch {
                errorMessage = error.localizedDescription
            }
        case .cloud(let project, _):
            startingId = project.id
            errorMessage = nil
            defer { startingId = nil }
            do {
                let client = try makeCloudClient()
                let latest = try await client.project(project.id)
                guard let media = latest.preparedMedia, media.frameCount >= 30 else {
                    throw CloudPlaybackError.invalidResult
                }
                let endFrame = Swift.min(300, media.frameCount)
                let job = try await client.generateMotion(project: latest, startFrame: 0, endFrame: endFrame)
                let status: OverlaySelection.CloudMotionStatus = .building(job.statusText)
                cloudStatuses[latest.id] = status
                replaceCloud(latest, status: status)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Changes whenever a chosen video starts or stops building, so the view
    /// can restart `pollWhileBuilding`.
    var pollKey: String {
        Slot.allCases.map { slot in
            selections[slot].map { "\($0.id):\($0.isBusy)" } ?? "-"
        }.joined(separator: "|")
    }

    /// Building motion runs on the server for minutes and reports only through
    /// the project document, so re-read the chosen videos while any is busy.
    func pollWhileBuilding(every interval: Duration = .seconds(3)) async {
        while !Task.isCancelled, selections.values.contains(where: \.isBusy) {
            try? await Task.sleep(for: interval)
            if Task.isCancelled { return }

            let busyLocalIds = Set(selections.values.compactMap { selection -> String? in
                if case .local(let project) = selection, project.isBusy { return project.id }
                return nil
            })
            for projectId in busyLocalIds {
                if let latest = try? await SkillLabClient.shared.project(id: projectId) {
                    replaceLocal(latest)
                }
            }

            let busyCloud = selections.values.compactMap { selection -> CloudProject? in
                if case .cloud(let project, _) = selection, selection.isBusy { return project }
                return nil
            }
            var seenCloudIds = Set<String>()
            for project in busyCloud where seenCloudIds.insert(project.id).inserted {
                await refreshCloudStatus(for: project)
            }
        }
    }

    private func refreshCloudStatus(for project: CloudProject) async {
        do {
            let client = try makeCloudClient()
            let latest = try await client.project(project.id)
            let status = await resolveCloudStatus(for: latest, using: client)
            cloudStatuses[latest.id] = status
            replaceCloud(latest, status: status)
        } catch is CancellationError {
            return
        } catch {
            let fallback: OverlaySelection.CloudMotionStatus = .failed(error.localizedDescription)
            cloudStatuses[project.id] = fallback
            replaceCloud(project, status: fallback)
        }
    }

    private func resolveCloudStatus(for project: CloudProject,
                                    using client: CloudReconstructionClient) async -> OverlaySelection.CloudMotionStatus {
        if project.state == "preparing" { return .preparing }
        if project.state != "ready" { return .failed(project.statusText) }

        if let activeId = project.activeJobId,
           let job = try? await client.job(activeId, project: project),
           job.isActive {
            if job.kind == "reconstructMotion" {
                return .building(job.statusText)
            }
        }

        if let reconId = project.latestReconstructionId {
            if let (_, _, assets) = try? await client.motionResult(reconId, project: project) {
                assets.close()
                return .ready(reconstructionId: reconId)
            }
        }

        return .needsBuild
    }

    private static func initialCloudStatus(for project: CloudProject) -> OverlaySelection.CloudMotionStatus {
        if project.state == "preparing" { return .preparing }
        if project.state != "ready" { return .failed(project.statusText) }
        if project.activeJobId != nil || project.latestReconstructionId != nil { return .checking }
        return .needsBuild
    }

    private func makeCloudClient() throws -> CloudReconstructionClient {
        guard let url = ApplicationEnvironment.apiBaseURL else { throw AccountAPIError.notConfigured }
        return try CloudReconstructionClient(apiURL: url, credentials: FirebaseAPICredentials.shared, environment: .current)
    }

    /// Updates every slot holding this local/server project.
    private func replaceLocal(_ project: SkillLabProject) {
        for (slot, current) in selections where current.id == project.id {
            chosen[slot] = project
            selections[slot] = .local(project)
        }
    }

    /// Updates every slot holding this cloud project.
    private func replaceCloud(_ project: CloudProject, status: OverlaySelection.CloudMotionStatus) {
        for (slot, current) in selections where current.id == project.id {
            selections[slot] = .cloud(project, motionStatus: status)
        }
    }
}
