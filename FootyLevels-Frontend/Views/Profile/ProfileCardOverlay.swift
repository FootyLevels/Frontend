import SwiftUI

/// The profile card. It grows out of the button's photo: the card opens from the photo's
/// circle while the photo moves to the middle and grows, then the details fade in.
/// Closing runs it backwards and hands back to the button.
struct ProfileCardOverlay: View {
    let user: UserInfo?
    var appState: AppStateViewModel? = nil
    /// The button the card grows from, in screen coordinates.
    let origin: CGRect
    let onClose: () -> Void
    let onLogOut: () -> Void

    @State private var expanded = false
    @State private var cardHeight: CGFloat = 380
    @State private var stats = ProfileStats()
    @State private var showingAccountData = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let avatarSize: CGFloat = 96
    private let avatarTop: CGFloat = 22
    /// Matches the prototype's curve: fast out of the photo, a long soft landing.
    private var morph: Animation { .timingCurve(0.32, 0.72, 0, 1, duration: 0.56) }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - 32
            let left = Swift.max(16, Swift.min(origin.maxX - width, geo.size.width - 16 - width))
            let maxTop = Swift.max(geo.safeAreaInsets.top + 8, geo.size.height - cardHeight - geo.safeAreaInsets.bottom - 16)
            let topY = Swift.max(geo.safeAreaInsets.top + 8, Swift.min(origin.minY, maxTop))
            ZStack(alignment: .topLeading) {
                backdrop
                card(width: width, left: left)
                    .offset(x: left, y: topY)
            }
        }
        .ignoresSafeArea()
        .task {
            stats = ProfileStats.onThisPhone()
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : morph) { expanded = true }
        }
        .sheet(isPresented: $showingAccountData) {
            if let appState {
                AccountDataSheet(appState: appState) {
                    showingAccountData = false
                    onClose()
                }
            }
        }
    }

    private var backdrop: some View {
        // A light frosted blur in the app's own appearance, so Learn still shows through.
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Color.black.opacity(0.15)
        }
        .opacity(expanded ? 1 : 0)
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .accessibilityElement()
        .accessibilityLabel("Close your profile")
        .accessibilityAddTraits(.isButton)
    }

    private func card(width: CGFloat, left: CGFloat) -> some View {
        // With Reduce Motion the card keeps its shape and simply fades.
        let open = expanded || reduceMotion
        let photo = open ? avatarSize : origin.width
        // Where the button sits inside the card, before it opens.
        let start = origin.minX - left
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(SL.raised)
            details
                .frame(width: width)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
            ProfileAvatar(url: user?.photoURL, style: .solid)
                .frame(width: photo, height: photo)
                .overlay(Circle().stroke(SL.raised, lineWidth: open ? 4 : 0))
                .position(x: open ? width / 2 : start + origin.width / 2,
                          y: open ? avatarTop + avatarSize / 2 : origin.height / 2)
        }
        .frame(width: width, height: cardHeight, alignment: .topLeading)
        .mask(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: open ? 34 : origin.height / 2, style: .continuous)
                .frame(width: open ? width : origin.width, height: open ? cardHeight : origin.height)
                .offset(x: open ? 0 : start)
        }
        .shadow(color: .black.opacity(expanded ? 0.4 : 0), radius: 30, y: 18)
        .opacity(reduceMotion ? (expanded ? 1 : 0) : 1)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    private var details: some View {
        VStack(spacing: 0) {
            // Top bar beside the centered avatar: sign-in method on the left, close button on the right.
            HStack(alignment: .top, spacing: 0) {
                signIn
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: avatarSize + 12, height: 1)
                HStack {
                    Spacer(minLength: 0)
                    closeButton
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: avatarSize, alignment: .top)
            .padding(.top, avatarTop)
            .fadeIn(expanded, delay: 0.2)

            VStack(spacing: 4) {
                Text(user?.shownName ?? "Your account")
                    .font(.geist(.title2, weight: .semibold))
                    .tracking(-0.4)
                    .multilineTextAlignment(.center)
                Text(stats.mostPractised.map { "Most practised: \($0)" } ?? "No reps logged yet")
                    .font(.geist(.subheadline))
                    .foregroundStyle(SL.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 14)
            .fadeIn(expanded, delay: 0.26)

            Rectangle().fill(SL.line).frame(height: 1)
                .padding(.top, 18)
                .fadeIn(expanded, delay: 0.3)

            // Local device progress stats
            VStack(alignment: .leading, spacing: 10) {
                Label("On this device", systemImage: "iphone")
                    .font(.geist(.caption, weight: .semibold))
                    .foregroundStyle(SL.muted)
                    .accessibilityAddTraits(.isHeader)

                HStack(alignment: .top, spacing: 12) {
                    stat(stats.repsLogged, "reps logged")
                    stat(stats.drillsDone, "drills done")
                    stat(stats.lessonsStarted, "lessons", spoken: "lessons started")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 14)
            .fadeIn(expanded, delay: 0.31)

            Rectangle().fill(SL.line).frame(height: 1)
                .padding(.top, 16)
                .fadeIn(expanded, delay: 0.32)

            VStack(spacing: 10) {
                if appState != nil {
                    Button {
                        showingAccountData = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.badge.shield.checkmark")
                                .font(.geist(.subheadline, weight: .semibold))
                                .foregroundStyle(SL.iconTileText)
                            Text("Account & Data")
                                .font(.geist(.subheadline, weight: .semibold))
                                .foregroundStyle(SL.ink)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.geist(.caption, weight: .semibold))
                                .foregroundStyle(SL.muted)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(SL.card, in: Capsule())
                        .overlay(Capsule().stroke(SL.cardBorder))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profileAccountAndData")
                    .accessibilityHint("Manage AI lesson consent or delete your account and data")
                }

                signOutButton
            }
            .padding(.top, 14)
            .fadeIn(expanded, delay: 0.34)
        }
        .foregroundStyle(SL.ink)
        .padding(.horizontal, 22)
        .padding(.bottom, 22)
        // The card is a fixed design around the photo; its text stops growing a few sizes up.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.geist(.footnote, weight: .bold))
                .foregroundStyle(SL.muted)
                .scaledFrame(width: 32, relativeTo: .footnote)
                .background(SL.card, in: Circle())
                .overlay(Circle().stroke(SL.cardBorder))
                .minimumTapArea()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close profile")
        .accessibilityIdentifier("profileCloseButton")
    }

    private var signOutButton: some View {
        Button(role: .destructive, action: onLogOut) {
            Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                .font(.geist(.subheadline, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(SL.errorText)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(SL.errorFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profileSignOut")
    }

    private var signIn: some View {
        HStack(alignment: .center, spacing: 8) {
            if user?.signInMethod == .google {
                Image("GoogleG")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: "envelope.fill")
                    .font(.geist(.subheadline))
                    .foregroundStyle(SL.muted)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(user?.signInMethod == .google ? "Google" : "Email")
                    .font(.geist(.subheadline, weight: .semibold))
                Text("account")
                    .font(.geist(.caption))
                    .foregroundStyle(SL.muted)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.top, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(user?.signInMethod == .google ? "Signed in with Google" : "Signed in with email")
    }

    private func stat(_ value: Int, _ label: String, spoken: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.geist(.title2, weight: .semibold).monospacedDigit())
                .tracking(-0.4)
            Text(label)
                .font(.geist(.caption))
                .foregroundStyle(SL.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(spoken ?? label)")
    }

    private func close() {
        guard expanded else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : morph) {
            expanded = false
        } completion: {
            onClose()
        }
    }
}

// MARK: - Account & Data management sheet

/// Manage AI lesson consent (`PUT /api/me/consents/lesson-ai`) and permanently delete
/// cloud account data (`DELETE /api/me/data`), fulfilling `LessonConsentSheet`'s promise
/// and App Store account-deletion guidelines.
struct AccountDataSheet: View {
    let appState: AppStateViewModel
    let onAccountDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isLoadingConsent = false
    @State private var isSavingConsent = false
    @State private var consentEnabled = false
    @State private var consentLoaded = false
    @State private var consentError: String?

    @State private var confirmDeleteStep1 = false
    @State private var confirmDeleteStep2 = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    private var hasServer: Bool { ApplicationEnvironment.apiBaseURL != nil }

    var body: some View {
        NavigationStack {
            List {
                aiConsentSection
                deleteAccountSection
            }
            .scrollContentBackground(.hidden)
            .background(SL.page)
            .slScreen()
            .navigationTitle("Account & Data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(isDeleting)
                }
            }
            .interactiveDismissDisabled(isDeleting)
            .task { await loadConsent() }
            .alert("Delete account & data?", isPresented: $confirmDeleteStep1) {
                Button("Continue", role: .destructive) { confirmDeleteStep2 = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This queues permanent deletion of your FootyLevels account data: private videos, 3D reconstructions, AI-generated lessons, and training circle posts and feedback.")
            }
            .alert("Permanently delete everything?", isPresented: $confirmDeleteStep2) {
                Button("Delete permanently", role: .destructive) { Task { await performDelete() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This action can't be undone. You will be signed out immediately while your stored files are permanently removed.")
            }
        }
        .tint(SL.tint)
    }

    private var aiConsentSection: some View {
        Section {
            if !hasServer {
                Text("Connect an account server to manage AI lesson consent.")
                    .font(.geist(.callout))
                    .foregroundStyle(SL.muted)
                    .listRowBackground(SL.card)
            } else if isLoadingConsent && !consentLoaded {
                HStack(spacing: 12) {
                    SLActivityIndicator(size: 18)
                    Text("Checking AI lesson consent…")
                        .font(.geist(.callout))
                        .foregroundStyle(SL.muted)
                }
                .listRowBackground(SL.card)
            } else {
                Toggle(isOn: Binding(
                    get: { consentEnabled },
                    set: { next in Task { await updateConsent(next) } }
                )) {
                    HStack(spacing: 8) {
                        Text("Allow AI lesson creation")
                            .foregroundStyle(SL.ink)
                        if isSavingConsent {
                            SLActivityIndicator(size: 14)
                        }
                    }
                }
                .disabled(isSavingConsent || isDeleting || !consentLoaded)
                .listRowBackground(SL.card)
                .accessibilityIdentifier("aiLessonConsentToggle")
            }

            if let consentError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .accessibilityHidden(true)
                    Text(consentError)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.geist(.footnote))
                .foregroundStyle(SL.errorText)
                .listRowBackground(SL.errorFill)
            }
        } header: {
            Text("AI Lessons")
        } footer: {
            Text("When enabled, clips you submit for lesson creation are sent to Google's Gemini model to write a private lesson. Turn this off at any time to stop future AI lesson requests.")
                .foregroundStyle(SL.muted)
        }
    }

    private var deleteAccountSection: some View {
        Section {
            if isDeleting {
                HStack(spacing: 12) {
                    SLActivityIndicator(size: 18, color: SL.errorText)
                    Text("Deleting account & data…")
                        .font(.geist(.callout, weight: .semibold))
                        .foregroundStyle(SL.errorText)
                }
                .listRowBackground(SL.errorFill)
            } else {
                Button(role: .destructive) {
                    deleteError = nil
                    confirmDeleteStep1 = true
                } label: {
                    Label("Delete account & data", systemImage: "trash")
                        .font(.geist(.subheadline, weight: .semibold))
                        .foregroundStyle(SL.errorText)
                }
                .disabled(!hasServer || isSavingConsent)
                .listRowBackground(SL.card)
                .accessibilityIdentifier("deleteAccountAndDataButton")
            }

            if let deleteError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .accessibilityHidden(true)
                    Text(deleteError)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.geist(.footnote))
                .foregroundStyle(SL.errorText)
                .listRowBackground(SL.errorFill)
            }
        } header: {
            Text("Delete Account & Data")
        } footer: {
            Text("Permanently removes your private videos, 3D reconstructions, AI-generated lessons, training circle posts and feedback, and account data from FootyLevels servers. You will be signed out immediately.")
                .foregroundStyle(SL.muted)
        }
    }

    private func loadConsent() async {
        guard hasServer else { return }
        if let cached = appState.lessonAIConsent {
            consentEnabled = cached
            consentLoaded = true
        }
        isLoadingConsent = true
        consentError = nil
        defer { isLoadingConsent = false }
        do {
            let accepted = try await appState.loadLessonAIConsent()
            consentEnabled = accepted
            consentLoaded = true
        } catch is CancellationError {
        } catch {
            consentError = error.localizedDescription
        }
    }

    private func updateConsent(_ accepted: Bool) async {
        let previous = consentEnabled
        consentEnabled = accepted
        isSavingConsent = true
        consentError = nil
        defer { isSavingConsent = false }
        do {
            try await appState.setLessonAIConsent(accepted)
            consentEnabled = appState.lessonAIConsent ?? accepted
        } catch is CancellationError {
            consentEnabled = previous
        } catch {
            consentEnabled = previous
            consentError = error.localizedDescription
        }
    }

    private func performDelete() async {
        isDeleting = true
        deleteError = nil
        defer { isDeleting = false }
        do {
            try await appState.deleteAccountAndData()
            dismiss()
            onAccountDeleted()
        } catch is CancellationError {
        } catch {
            deleteError = error.localizedDescription
        }
    }
}

private extension View {
    /// Fades the card's details in after the card has opened, and out at once when it closes.
    func fadeIn(_ shown: Bool, delay: Double) -> some View {
        opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 8)
            .animation(shown ? .easeOut(duration: 0.3).delay(delay) : .easeIn(duration: 0.12), value: shown)
    }
}
