import HNCore
import SwiftUI

/// Dedicated App Icon picker rendered as a full-width Apollo-style row list inside a `ScrollView`
/// (avoiding SwiftUI `Form`/`List` multi-button tap merging and stale `alternateIconName` overwrites).
struct AppIconSettingsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var activeIcon: AppSettings.AppIconChoice = PlatformAppIcon.currentIcon
    @State private var pendingIcon: AppSettings.AppIconChoice?
    @State private var lastAppliedAt: Date?

    private var palette: ThemePalette {
        ThemePalette.resolve(settings: env.settings, systemColorScheme: systemColorScheme)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                activeIconCard
                iconListCard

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
                if let lastAppliedAt, Date().timeIntervalSince(lastAppliedAt) < 5 {
                    return
                }
                let synced = PlatformAppIcon.currentIcon
                activeIcon = synced
                env.settings.appIcon = synced
            }
    }

    private var activeIconCard: some View {
        HStack(spacing: 14) {
            appIconPreview(for: activeIcon)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(palette.separator, lineWidth: 0.75)
                }
                .shadow(color: .black.opacity(0.16), radius: 5, y: 2)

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

    private var iconListCard: some View {
        VStack(spacing: 0) {
            ForEach(
                Array(AppSettings.AppIconChoice.allCases.enumerated()),
                id: \.element.id
            ) { index, choice in
                let selected = activeIcon == choice
                let isPending = pendingIcon == choice

                Button {
                    selectIcon(choice)
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            appIconPreview(for: choice)
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay {
                                    if isPending {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(Color.black.opacity(0.45))
                                            .overlay {
                                                ProgressView()
                                                    .tint(.white)
                                            }
                                    }
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            selected ? palette.accent : palette.separator,
                                            lineWidth: selected ? 2 : 0.75
                                        )
                                }
                                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(choice.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text(subtitle(for: choice))
                                .font(.system(size: 13))
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22, weight: selected ? .semibold : .regular))
                            .foregroundStyle(
                                selected ? palette.accent : palette.tertiaryText.opacity(0.45)
                            )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                    .background(selected ? palette.accent.opacity(0.08) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactileButtonStyle(pressedScale: 0.985))
                .disabled(pendingIcon != nil)
                .accessibilityIdentifier("app-icon-\(choice.rawValue)")
                .accessibilityLabel(choice.title)
                .accessibilityValue(selected ? "Selected" : "")
                .accessibilityAddTraits(selected ? .isSelected : [])

                if index < AppSettings.AppIconChoice.allCases.count - 1 {
                    Rectangle()
                        .fill(palette.separator)
                        .frame(height: 0.5)
                        .padding(.leading, 80)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.surface)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
    }

    private func subtitle(for choice: AppSettings.AppIconChoice) -> String {
        switch choice {
        case .codeRoll: "Default orange code roll"
        case .darkRoll: "Stealth dark code roll"
        case .stallHacker: "Midnight stall coding"
        case .porcelainThrone: "Classic porcelain throne"
        case .theThinker: "Deep reading contemplation"
        case .cyberThrone: "Neon terminal throne"
        case .tileTerminal: "Pixel mosaic terminal"
        case .occupiedStall: "Minimalist stall door"
        case .classicY: "Classic Hacker News Y"
        }
    }

    private func selectIcon(_ choice: AppSettings.AppIconChoice) {
        guard pendingIcon == nil else { return }
        if activeIcon == choice, PlatformAppIcon.currentIcon == choice {
            return
        }
        PlatformHaptics.selection(enabled: env.settings.hapticsEnabled)
        pendingIcon = choice
        Task {
            do {
                try await PlatformAppIcon.apply(choice)
                withAnimation(HNMotion.adaptive(HNMotion.quick, reduceMotion: reduceMotion)) {
                    activeIcon = choice
                }
                env.settings.appIcon = choice
                lastAppliedAt = Date()
                env.showToast(
                    "App icon updated to \(choice.title)",
                    systemImage: "checkmark.circle.fill",
                    style: .success
                )
            } catch {
                let synced = PlatformAppIcon.currentIcon
                activeIcon = synced
                env.settings.appIcon = synced
                env.showToast(
                    error.localizedDescription,
                    systemImage: "exclamationmark.triangle",
                    style: .error
                )
            }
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
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(choice == .occupiedStall ? Color(hex: 0x1B1D23) : Color(hex: 0xFF6600))
            Image(
                systemName: choice == .classicY ? "y.square" :
                    (choice == .occupiedStall ? "door.left.hand.closed" : "scroll.fill")
            )
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.white)
        }
    }
}
