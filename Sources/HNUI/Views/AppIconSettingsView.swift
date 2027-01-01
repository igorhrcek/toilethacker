import HNCore
import SwiftUI

/// Dedicated App Icon picker backed by `ScrollView` (avoiding SwiftUI `Form`/`List`
/// multi-button tap merging so every icon tile receives strictly isolated taps).
struct AppIconSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var activeIcon: AppSettings.AppIconChoice = PlatformAppIcon.currentIcon
    @State private var pendingIcon: AppSettings.AppIconChoice?

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                activeIconCard
                iconGridCard

                Text("All 9 icons support Light, Dark, and iOS Home Screen Tinted styles.")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 6)
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("App Icon")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .onAppear {
                let synced = PlatformAppIcon.currentIcon
                activeIcon = synced
                env.settings.appIcon = synced
            }
    }

    private var activeIconCard: some View {
        HStack(spacing: 14) {
            appIconPreview(for: activeIcon)
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(palette.separator, lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(0.16), radius: 4, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(activeIcon.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                Text(activeIcon == .codeRoll ? "Default Icon" : "Active Home Screen Icon")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondaryText)
            }

            Spacer(minLength: 8)

            if activeIcon != .codeRoll {
                Button {
                    selectIcon(.codeRoll)
                } label: {
                    Text("Reset")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(Capsule().fill(palette.accent.opacity(0.14)))
                }
                .buttonStyle(TactileButtonStyle(pressedScale: 0.94))
                .disabled(pendingIcon != nil)
                .accessibilityIdentifier("app-icon-reset")
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.surface)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
    }

    private var iconGridCard: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3),
            spacing: 18
        ) {
            ForEach(AppSettings.AppIconChoice.allCases) { choice in
                let selected = activeIcon == choice
                let isPending = pendingIcon == choice

                Button {
                    selectIcon(choice)
                } label: {
                    VStack(spacing: 8) {
                        ZStack(alignment: .bottomTrailing) {
                            appIconPreview(for: choice)
                                .frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay {
                                    if isPending {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(Color.black.opacity(0.45))
                                            .overlay {
                                                ProgressView()
                                                    .tint(.white)
                                            }
                                    }
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            selected ? palette.accent : palette.separator,
                                            lineWidth: selected ? 2.5 : 0.75
                                        )
                                }
                                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)

                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .background(Circle().fill(palette.surface).padding(1))
                                    .offset(x: 4, y: 4)
                            }
                        }

                        Text(choice.title)
                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? palette.primaryText : palette.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactileButtonStyle(pressedScale: 0.95))
                .disabled(pendingIcon != nil)
                .accessibilityIdentifier("app-icon-\(choice.rawValue)")
                .accessibilityLabel(choice.title)
                .accessibilityValue(selected ? "Selected" : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.surface)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
    }

    private func selectIcon(_ choice: AppSettings.AppIconChoice) {
        guard pendingIcon == nil, choice != activeIcon else { return }
        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
        pendingIcon = choice
        Task {
            do {
                try await PlatformAppIcon.apply(choice)
            } catch {
                env.showToast(
                    error.localizedDescription,
                    systemImage: "exclamationmark.triangle",
                    style: .error
                )
            }
            let synced = PlatformAppIcon.currentIcon
            activeIcon = synced
            env.settings.appIcon = synced
            pendingIcon = nil
        }
    }

    @ViewBuilder
    private func appIconPreview(for choice: AppSettings.AppIconChoice) -> some View {
        #if os(iOS)
            if let uiImage = UIImage(named: choice.previewAssetName) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                fallbackIconTile(for: choice)
            }
        #else
            fallbackIconTile(for: choice)
        #endif
    }

    private func fallbackIconTile(for choice: AppSettings.AppIconChoice) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(choice == .occupiedStall ? Color(hex: 0x1B1D23) : Color(hex: 0xFF6600))
            Image(
                systemName: choice == .classicY ? "y.square" :
                    (choice == .occupiedStall ? "door.left.hand.closed" : "scroll.fill")
            )
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(.white)
        }
    }
}
