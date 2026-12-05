//
//  EmailSignUpView.swift
//  FootyLevels-Frontend
//
//  Created by Digaant Dogra on 2025-12-07.
//
import SwiftUI

/// Pushed onto `AuthPage`'s navigation stack, so it has no stack of its own.
struct EmailSignUpView: View {
    @Binding var appState:AppStateViewModel

    @State private var signUpVM = UserSigninViewModel()
    @State private var confirmPassword = ""

    private enum Field { case name, email, password, confirm }
    @FocusState private var focus: Field?

    // Simple computed property for password validation feedback
    var passwordsMatch: Bool {
        return signUpVM.password == confirmPassword
    }

    /// Disable the button if passwords don't match or required fields are empty.
    private var canSignUp: Bool {
        passwordsMatch && !signUpVM.email.isEmpty && !signUpVM.password.isEmpty && !signUpVM.name.isEmpty && !signUpVM.isLoading
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Create Your Account")
                    .font(SL.display(.largeTitle))
                    .foregroundStyle(SL.ink)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 20)

                // --- Name Input ---
                VStack(alignment: .leading, spacing: 8) {
                    Text("Full Name").font(.geist(.headline)).foregroundStyle(SL.ink)
                    TextField("Your name", text: $signUpVM.name)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .email }
                        .disabled(signUpVM.isLoading)
                        .slField()
                }

                // --- Email Input ---
                VStack(alignment: .leading, spacing: 8) {
                    Text("Email Address").font(.geist(.headline)).foregroundStyle(SL.ink)
                    TextField("you@example.com", text: $signUpVM.email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .disabled(signUpVM.isLoading)
                        .slField()
                }

                // --- Password Input ---
                // .newPassword lets iOS suggest a strong password and save it.
                VStack(alignment: .leading, spacing: 8) {
                    Text("Password").font(.geist(.headline)).foregroundStyle(SL.ink)
                    SecureField("Create a password", text: $signUpVM.password)
                        .textContentType(.newPassword)
                        .focused($focus, equals: .password)
                        .submitLabel(.next)
                        .onSubmit { focus = .confirm }
                        .disabled(signUpVM.isLoading)
                        .slField()
                }

                // --- Confirm Password Input ---
                VStack(alignment: .leading, spacing: 8) {
                    Text("Confirm Password").font(.geist(.headline)).foregroundStyle(SL.ink)
                    SecureField("Re-enter password", text: $confirmPassword)
                        .textContentType(.newPassword)
                        .focused($focus, equals: .confirm)
                        .submitLabel(.go)
                        .onSubmit(signUp)
                        .disabled(signUpVM.isLoading)
                        .slField()

                    // Validation Message
                    if !confirmPassword.isEmpty && !passwordsMatch {
                        Text("Passwords do not match.")
                            .foregroundStyle(SL.errorText)
                            .font(.geist(.callout))
                    }
                }

                if let error = signUpVM.errorMessage {
                    Text(error).foregroundStyle(SL.errorText).font(.geist(.callout))
                }

                // --- Sign Up Button ---
                Button(action: signUp) {
                    HStack(spacing: 8) {
                        if signUpVM.isLoading {
                            SLActivityIndicator(size: 16, color: SL.muted)
                        }
                        Text(signUpVM.isLoading ? "Creating account…" : "Sign Up")
                    }
                }
                .buttonStyle(.slPrimaryWide)
                .disabled(!canSignUp)
                .padding(.top, 10)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(SL.page.ignoresSafeArea())
        .slScreen()
        .navigationTitle("Sign Up")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func signUp() {
        guard canSignUp else { return }
        Task {
            if let user = await signUpVM.signUpWithEmail() {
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
        EmailSignUpView(appState: .constant(AppStateViewModel()))
    }
}
