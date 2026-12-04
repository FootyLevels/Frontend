//
//  EmailLoginViewModel.swift
//  FootyLevels-Frontend
//
//  Created by Digaant Dogra on 2025-12-07.
//

import SwiftUI
import FirebaseAuth

@MainActor
@Observable
final class UserLoginViewModel{
    var email: String = ""
    var password:String = ""
    var errorMessage: String? = nil
    var resetMessage: String? = nil
    var isLoading: Bool = false
    var isResettingPassword: Bool = false

    func loginWithEmail() async -> UserInfo?{
        guard !isLoading, !isResettingPassword else { return nil }
        // Reset error at start of attempt
        self.errorMessage = nil
        self.resetMessage = nil
        self.isLoading = true
        defer { self.isLoading = false } // Turn off loading when function finishes

        // Basic Validation
        guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else {
            self.errorMessage = "Please fill in all fields."
            return nil
        }

        do {
            let user = try await AuthManager.shared.loginWithEmail(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            return user
        } catch {
            self.errorMessage = Self.message(for: error)
        }

        return nil
    }

    func sendPasswordReset() async {
        guard !isLoading, !isResettingPassword else { return }
        self.errorMessage = nil
        self.resetMessage = nil

        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            self.errorMessage = "Enter your email address above, then tap Forgot password?."
            return
        }

        self.isResettingPassword = true
        defer { self.isResettingPassword = false }

        do {
            try await AuthManager.shared.sendPasswordReset(to: trimmed)
            self.resetMessage = "Password reset email sent to \(trimmed). Check your inbox."
        } catch {
            self.errorMessage = Self.message(for: error)
        }
    }

    /// Maps a Firebase error to something worth showing a person.
    ///
    /// Switches on `AuthErrorCode` rather than comparing
    /// `localizedDescription` to English strings: those change between SDK
    /// releases and are translated on a non-English device, so matching them
    /// silently stops working. The `default` also guarantees a message —
    /// previously an unrecognised error left this nil and the UI showed
    /// nothing at all.
    private static func message(for error: Error) -> String {
        guard let code = AuthErrorCode(rawValue: (error as NSError).code) else {
            return error.localizedDescription
        }

        switch code {
        case .invalidEmail:
            return "Email format is incorrect."
        case .wrongPassword, .invalidCredential, .userNotFound:
            return "Wrong email or password."
        case .userDisabled:
            return "That account has been disabled."
        case .tooManyRequests:
            return "Too many attempts. Try again in a moment."
        case .networkError:
            return "Network error. Check your connection and try again."
        default:
            return error.localizedDescription
        }
    }
    
    func signInWithGoogle() async throws -> UserInfo?{
        guard !isLoading else { return nil }
        self.errorMessage = nil
        self.isLoading = true
        defer { self.isLoading = false }

        let token = try await GoogleService().signInWithGoogle()
        let userInfo = try await AuthManager.shared.signInWithGoogle(token: token)

        return userInfo
    }
    
}
