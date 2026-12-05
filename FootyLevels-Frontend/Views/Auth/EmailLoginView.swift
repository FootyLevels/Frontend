//
//  EmailLoginView.swift
//  FootyLevels-Frontend
//
//  Created by Digaant Dogra on 2025-12-07.
//

import SwiftUI

/// Pushed onto `AuthPage`'s navigation stack, so it has no stack of its own.
struct EmailLoginView: View {
    @State private var emailVM = UserLoginViewModel()
    @Binding var appState:AppStateViewModel

    private enum Field { case email, password }
    @FocusState private var focus: Field?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Welcome Back")
                    .font(SL.display(.largeTitle))
                    .foregroundStyle(SL.ink)
                    .padding(.bottom, 30)

                // --- Email Input ---
                VStack(alignment: .leading, spacing: 8) {
                    Text("Email Address").font(.geist(.headline)).foregroundStyle(SL.ink)
                    TextField("you@example.com", text: $emailVM.email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .disabled(emailVM.isLoading || emailVM.isResettingPassword)
                        .slField()
                }

                // --- Password Input ---
                VStack(alignment: .leading, spacing: 8) {
                    Text("Password").font(.geist(.headline)).foregroundStyle(SL.ink)
                    SecureField("Enter your password", text: $emailVM.password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(logIn)
                        .disabled(emailVM.isLoading || emailVM.isResettingPassword)
                        .slField()

                    HStack {
                        Spacer()
                        Button {
                            focus = nil
                            Task { await emailVM.sendPasswordReset() }
                        } label: {
                            HStack(spacing: 6) {
                                if emailVM.isResettingPassword {
                                    SLActivityIndicator(size: 14)
                                }
                                Text(emailVM.isResettingPassword ? "Sending reset email…" : "Forgot password?")
                                    .font(.geist(.footnote, weight: .semibold))
                                    .foregroundStyle(SL.link)
                            }
                            .minimumTapArea()
                        }
                        .buttonStyle(.plain)
                        .disabled(emailVM.isLoading || emailVM.isResettingPassword)
                        .accessibilityIdentifier("forgotPasswordButton")
                    }
                }

                // MARK: --- Status & Error Message Display ---
                if let resetMessage = emailVM.resetMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .accessibilityHidden(true)
                        Text(resetMessage)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.geist(.callout))
                    .foregroundStyle(SL.good)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SL.tick, in: RoundedRectangle(cornerRadius: 12))
                    .transition(.opacity)
                }

                if let errorMessage = emailVM.errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(SL.errorText)
                        .font(.geist(.callout))
                        .multilineTextAlignment(.center)
                        .transition(.opacity) // Fade in effect
                }

                // --- Sign In Button ---
                Button(action: logIn) {
                    HStack(spacing: 8) {
                        if emailVM.isLoading {
                            SLActivityIndicator(size: 16, color: SL.muted)
                        }
                        Text(emailVM.isLoading ? "Signing in…" : "Sign in")
                    }
                }
                .buttonStyle(.slPrimaryWide)
                .disabled(emailVM.isLoading || emailVM.isResettingPassword)
                .padding(.top, 12)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(SL.page.ignoresSafeArea())
        .slScreen()
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func logIn() {
        guard !emailVM.isLoading else { return }
        Task {
            if let user = await emailVM.loginWithEmail() {
                // Drop the keyboard so it doesn't sit over the sign-in splash.
                focus = nil
                appState.currentUser = user
                appState.isLoggedIn = .loggedIn
            }
        }
    }
}

// Preview
#Preview {
    NavigationStack {
        EmailLoginView(appState: .constant(AppStateViewModel()))
    }
}
