import HNCore
import SwiftUI

/// Clean, trustworthy Sign In & Create Account sheet backed directly by `news.ycombinator.com`.
public struct AuthSheetView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel: AuthViewModel

    public init(initialMode: AuthSheetMode = .signIn) {
        _viewModel = State(initialValue: AuthViewModel(mode: initialMode))
    }

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    // Clean branding header using the user's active app icon
                    VStack(spacing: 8) {
                        brandIcon
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(palette.separator, lineWidth: 0.75)
                            }
                            .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                        Text("Hacker News Account")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(palette.primaryText)
                        Text("Vote, comment, submit stories, and sync favorites.")
                            .font(.system(size: 14))
                            .foregroundStyle(palette.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 12)

                    Picker("Mode", selection: $viewModel.mode) {
                        ForEach(AuthSheetMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 12) {
                        TextField("Username", text: $viewModel.username)
                        #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .textContentType(.username)
                        #endif
                            .autocorrectionDisabled()
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(palette.surface)
                            )

                        SecureField("Password", text: $viewModel.password)
                        #if os(iOS)
                            .textContentType(viewModel.mode == .signUp ? .newPassword : .password)
                        #endif
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(palette.surface)
                            )

                        if viewModel.mode == .signUp {
                            SecureField("Confirm Password", text: $viewModel.confirmPassword)
                            #if os(iOS)
                                .textContentType(.newPassword)
                            #endif
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(palette.surface)
                                )
                        }
                    }

                    if let hint = viewModel.validationHint {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle")
                            Text(hint)
                            Spacer()
                        }
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryText)
                    }

                    if let error = viewModel.errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(error)
                            Spacer()
                        }
                        .font(.callout)
                        .foregroundStyle(.red)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.red.opacity(0.08)))
                    }

                    Button {
                        Task { await viewModel.submit(using: env) }
                    } label: {
                        HStack {
                            if viewModel.isSubmitting {
                                ProgressView().tint(.white)
                            } else {
                                Text(viewModel.mode == .signIn ? "Sign In" : "Create Account")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .foregroundStyle(.white)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(viewModel.canSubmit ? palette.accent : palette.accent.opacity(0.4))
                        )
                    }
                    .buttonStyle(TactileButtonStyle())
                    .disabled(!viewModel.canSubmit)

                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield")
                            .font(.caption)
                        Text(
                            "Your session cookie is stored only in Apple Keychain and sent directly to news.ycombinator.com."
                        )
                        .font(.caption)
                    }
                    .foregroundStyle(palette.tertiaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                }
                .padding(20)
            }
            .background(palette.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(palette.accent)
    }

    @ViewBuilder
    private var brandIcon: some View {
        #if os(iOS)
            if let uiImage = UIImage(named: env.settings.appIcon.previewAssetName) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                fallbackBrandIcon
            }
        #else
            fallbackBrandIcon
        #endif
    }

    private var fallbackBrandIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.accent)
            Text("Y")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
    }
}
