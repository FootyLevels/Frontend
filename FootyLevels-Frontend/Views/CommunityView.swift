import SwiftUI

struct CommunityView: View {
    let hasAccount: Bool
    var appState: AppStateViewModel? = nil
    @State private var model = CommunityViewModel()
    @State private var form: CircleEntryForm.Kind?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            HeroPage { topInset in
                TabHero(eyebrow: "TRAIN TOGETHER",
                        title: "Your people.\nYour next attempt.",
                        subtitle: "Share an attempt with a private circle and get feedback pinned to the exact moment.",
                        art: .still("LessonThumb-jockey-inside"),
                        appState: appState, topInset: topInset) {
                    if hasAccount {
                        Button("Create circle") { form = .create }
                            .buttonStyle(HeroPrimaryButtonStyle(symbol: "plus"))
                        Button { form = .join } label: { Label("Join with code", systemImage: "person.badge.plus") }
                            .buttonStyle(.heroGlass)
                    }
                }
                .disabled(hasAccount && (model.client == nil || model.isWorking))
                .accessibilityIdentifier("community-introduction")
            } content: {
                VStack(alignment: .leading, spacing: 16) {
                    if hasAccount { signedInContent } else { signInMessage }
                }
                .padding(.horizontal, 18)
            }
            .refreshable { if hasAccount { await model.refresh() } }
            .task(id: scenePhase) { if hasAccount && scenePhase == .active { await model.watch() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { model.stop() } }
            .onDisappear { model.stop() }
            .sheet(item: $form) { kind in CircleEntryForm(kind: kind, model: model) }
        }.tint(SL.tint)
    }

    private var signInMessage: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.geist(.title2)).foregroundStyle(SL.tint).accessibilityHidden(true)
            Text("Sign in to train together").font(.geist(.headline)).foregroundStyle(SL.ink)
            Text("Training circles belong to your account. Sign in from the account screen to create or join one. The included example stays on this device.")
                .font(.geist(.subheadline)).foregroundStyle(SL.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).pageCard()
        .accessibilityIdentifier("community-sign-in-required")
    }

    private var signedInContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageSectionHeader(title: "Your circles", count: model.circles.isEmpty ? nil : model.circles.count) {
                if model.isLoading && !model.circles.isEmpty { SLActivityIndicator(size: 14) }
            }
            if let error = model.errorMessage { CommunityNotice(message: error) }
            if model.isLoading && model.circles.isEmpty {
                SLLoadingState(title: "Loading your circles…", detail: "Checking the private groups linked to your account.")
            }
            if !model.isLoading && model.circles.isEmpty && model.errorMessage == nil {
                CommunityEmpty(title: "Start with your training partners",
                               text: "Create a circle for friends or teammates, or join one with an invite code.",
                               icon: "person.3")
            }
            if let client = model.client {
                ForEach(model.circles) { circle in
                    NavigationLink {
                        CircleDetailView(circle: circle, client: client)
                    } label: { CircleCard(circle: circle) }
                        .buttonStyle(.pressableCard)
                }
            }
            Label("Only members see what's shared. Everything else stays private.", systemImage: "lock")
                .font(.geist(.footnote)).foregroundStyle(SL.muted)
                .padding(.top, 4)
        }
    }
}

private struct CircleCard: View {
    let circle: TrainingCircle

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(circle.name)
                        .font(.geist(.title3, weight: .semibold)).tracking(-0.3)
                        .foregroundStyle(SL.ink)
                    if !circle.description.isEmpty {
                        Text(circle.description).font(.geist(.subheadline)).foregroundStyle(SL.muted).lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.geist(.footnote, weight: .bold))
                    .foregroundStyle(SL.onGreen)
                    .scaledFrame(width: 30, relativeTo: .footnote)
                    .background(SL.tint, in: Circle())
                    .accessibilityHidden(true)
            }
            HStack(spacing: 10) {
                MemberStack(members: circle.members)
                Text("\(circle.memberCount) \(circle.memberCount == 1 ? "member" : "members")")
                    .font(.geist(.caption)).foregroundStyle(SL.muted)
                Spacer(minLength: 0)
                StatusChip(text: "Private", tone: .neutral)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pageCard()
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Up to four overlapping initials, so a circle reads as people at a glance.
private struct MemberStack: View {
    let members: [TrainingCircle.Member]

    var body: some View {
        HStack(spacing: -8) {
            ForEach(Array(members.prefix(4).enumerated()), id: \.element.id) { index, member in
                Text(initials(member.displayName))
                    .font(.geist(.caption2, weight: .semibold))
                    .foregroundStyle(.white)
                    .scaledFrame(width: 28, relativeTo: .caption2)
                    .background(Self.colors[index % Self.colors.count], in: Circle())
                    .overlay(Circle().stroke(SL.card, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }

    private static let colors: [Color] = [SL.avatarFill, Color(uiColor: SL.overlayFirst), Color(uiColor: SL.overlaySecond), Color(hex: "5E5E5E")]

    private func initials(_ name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

struct CommunityNotice: View {
    let message: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").font(.geist(.body, weight: .semibold)).accessibilityHidden(true)
            Text(message).font(.geist(.callout)).fixedSize(horizontal: false, vertical: true)
        }
            .foregroundStyle(SL.errorText).frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(SL.errorFill, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("community-error")
    }
}

struct CommunityEmpty: View {
    let title: String
    let text: String
    let icon: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).font(.geist(.title2)).foregroundStyle(SL.green).accessibilityHidden(true)
            Text(title).font(.geist(.headline)).foregroundStyle(SL.ink).accessibilityAddTraits(.isHeader)
            Text(text).font(.geist(.callout)).foregroundStyle(SL.muted).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20).pageCard()
    }
}

private struct CircleEntryForm: View {
    enum Kind: String, Identifiable { case create, join; var id: String { rawValue } }
    let kind: Kind
    @Bindable var model: CommunityViewModel
    @State private var name = ""
    @State private var description = ""
    @State private var code = ""
    @Environment(\.dismiss) private var dismiss
    private var valid: Bool {
        if kind == .join { return !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && code.count <= 128 }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 80 && description.count <= 240
    }
    var body: some View {
        NavigationStack {
            Form {
                if kind == .create {
                    Section("Your training circle") {
                        TextField("Circle name", text: $name).accessibilityIdentifier("circle-name").disabled(model.isWorking)
                        TextField("What are you working on? (optional)", text: $description, axis: .vertical).lineLimit(3...5).disabled(model.isWorking)
                        Text("Name: \(name.count)/80 · Description: \(description.count)/240").font(.geist(.caption)).foregroundStyle(SL.muted)
                    }
                    Section { Text("Your circle starts with you. Generate an invite code inside the circle when you're ready to add people.").foregroundStyle(SL.muted) }
                } else {
                    Section("Invite code") {
                        TextField("Enter the code", text: $code).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("circle-invite-code").disabled(model.isWorking)
                        Text("Ask the circle owner for a current invite code. By joining, you can see shared attempts and your name appears to other members.").foregroundStyle(SL.muted)
                    }
                }
                if let error = model.errorMessage { Section { CommunityNotice(message: error) } }
                Section {
                    Button {
                        Task {
                            let saved = kind == .create ? await model.create(name: name, description: description) : await model.join(code: code)
                            if saved { dismiss() }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if model.isWorking { SLActivityIndicator(size: 16, color: SL.onGreen) }
                            Text(model.isWorking ? (kind == .create ? "Creating circle…" : "Joining circle…") : (kind == .create ? "Create private circle" : "Join circle"))
                        }
                    }
                    .buttonStyle(.slPrimaryWide)
                    .disabled(!valid || model.isWorking)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }
            .scrollContentBackground(.hidden).background(SL.page).slScreen()
            .navigationTitle(kind == .create ? "Create circle" : "Join circle").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(model.isWorking) } }
            .interactiveDismissDisabled(model.isWorking)
        }.tint(SL.tint)
    }
}
