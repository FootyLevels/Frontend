import SwiftUI

/// Enter and verify the Skill Lab server address.
///
/// The address is only saved after `/api/health` answers from it, so a typo or
/// a server still in `local` mode is caught here rather than surfacing later as
/// an empty project list.
struct ServerSettingsView: View {
    /// Addresses the server last reported for other devices, offered as
    /// one-tap choices.
    var suggestions: [String] = []
    var onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var address = ServerSettings.address
    @State private var isTesting = false
    @State private var result: TestResult?

    private enum TestResult {
        case success(SkillLabHealth)
        case failure(String)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Eyebrow(text: "SERVER ADDRESS", color: SL.muted)
                        TextField("http://192.168.1.42:8000", text: $address)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: address) { _, _ in result = nil }
                            .slField()
                        Text(instructions)
                            .font(.geist(.footnote))
                            .foregroundStyle(SL.muted)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .slPanel()

                    if !suggestions.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Eyebrow(text: "REPORTED BY THE SERVER", color: SL.muted)
                            ForEach(suggestions, id: \.self) { url in
                                Button {
                                    address = url
                                } label: {
                                    HStack {
                                        Text(url)
                                            .font(.geistMono(.subheadline))
                                            .foregroundStyle(SL.ink)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Image(systemName: "arrow.up.left")
                                            .font(.geist(.caption, weight: .semibold))
                                            .foregroundStyle(SL.muted)
                                    }
                                    .padding(12)
                                    .frame(minHeight: 44)
                                    .background(SL.raised, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(SL.cardBorder))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .slPanel()
                    }

                    if let result {
                        resultRow(result)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .slPanel()
                    }

                    VStack(spacing: 12) {
                        Button {
                            Task { await testAndSave() }
                        } label: {
                            HStack(spacing: 8) {
                                if isTesting {
                                    SLActivityIndicator(size: 16, color: SL.onGreen)
                                }
                                Text(isTesting ? "Testing connection…" : "Test and Save")
                            }
                        }
                        .buttonStyle(.slPrimaryWide)
                        .disabled(isTesting || ServerSettings.normalize(address) == nil)

                        #if targetEnvironment(simulator)
                        Button("Use This Mac (127.0.0.1)") {
                            address = ServerSettings.defaultAddress
                        }
                        .buttonStyle(.slSecondary)
                        .frame(maxWidth: .infinity)
                        #endif
                    }
                }
                .padding(18)
            }
            .background(SL.page)
            .slScreen()
            .navigationTitle("Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(SL.tint)
    }

    private var instructions: String {
        #if targetEnvironment(simulator)
        "The Simulator reaches a server on this Mac at 127.0.0.1 in the default local mode."
        #else
        "Enter the local network address shown by your FootyLevels server. Both devices need to be on the same Wi-Fi network."
        #endif
    }

    @ViewBuilder
    private func resultRow(_ result: TestResult) -> some View {
        switch result {
        case .success(let health):
            VStack(alignment: .leading, spacing: 4) {
                Label("Connected", systemImage: "checkmark.circle.fill")
                    .font(.geist(.subheadline, weight: .semibold))
                    .foregroundStyle(SL.good)
                if let network = health.network {
                    Text("Network mode: \(network.mode)")
                        .font(.geist(.caption))
                        .foregroundStyle(SL.muted)
                }
            }
        case .failure(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(SL.errorText)
                .font(.geist(.subheadline))
        }
    }

    private func testAndSave() async {
        guard let url = ServerSettings.normalize(address) else { return }
        isTesting = true
        defer { isTesting = false }
        do {
            let health = try await SkillLabClient.shared.health(at: url)
            result = .success(health)
            // Store the normalised form, so a pasted `/api/health` URL doesn't
            // get the path appended twice later.
            ServerSettings.address = url.absoluteString
            onSave()
            try? await Task.sleep(for: .milliseconds(600))
            dismiss()
        } catch {
            result = .failure(error.localizedDescription)
        }
    }
}
