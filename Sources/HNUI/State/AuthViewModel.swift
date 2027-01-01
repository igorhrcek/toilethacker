import Foundation
import HNCore
import Observation

/// Handles Hacker News Sign In and Create Account (Sign Up) validation and submission.
@MainActor
@Observable
public final class AuthViewModel {
    public var mode: AuthSheetMode
    public var username = ""
    public var password = ""
    public var confirmPassword = ""
    public var isSubmitting = false
    public var errorMessage: String?

    public init(mode: AuthSheetMode = .signIn) {
        self.mode = mode
    }

    public var canSubmit: Bool {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !password.isEmpty, !isSubmitting else { return false }
        if mode == .signUp {
            return password.count >= 8 && password == confirmPassword
        }
        return true
    }

    public var validationHint: String? {
        guard mode == .signUp else { return nil }
        if !password.isEmpty, password.count < 8 {
            return "Hacker News requires at least 8 characters."
        }
        if !confirmPassword.isEmpty, password != confirmPassword {
            return "Passwords do not match."
        }
        return nil
    }

    public func submit(using env: AppEnvironment) async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let session: HNSession
            switch mode {
            case .signIn:
                session = try await env.repository.signIn(username: username, password: password)
            case .signUp:
                guard password == confirmPassword else {
                    errorMessage = "Passwords do not match."
                    return
                }
                session = try await env.repository.signUp(username: username, password: password)
            }
            await env.didSignIn(session)
        } catch {
            PlatformHaptics.error(enabled: env.settings.hapticsEnabled)
            errorMessage = error.localizedDescription
        }
    }
}
