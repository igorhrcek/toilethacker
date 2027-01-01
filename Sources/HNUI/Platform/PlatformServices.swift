import HNCore
import SwiftUI

#if os(iOS)
    import SafariServices
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

/// Clean cross-platform haptic feedback helper (`UIImpactFeedbackGenerator` on iOS).
@MainActor
public enum PlatformHaptics {
    public static func light(enabled: Bool) {
        guard enabled else { return }
        #if os(iOS)
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        #endif
    }

    public static func medium(enabled: Bool) {
        guard enabled else { return }
        #if os(iOS)
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
        #endif
    }

    public static func selection(enabled: Bool) {
        guard enabled else { return }
        #if os(iOS)
            let generator = UISelectionFeedbackGenerator()
            generator.selectionChanged()
        #endif
    }

    public static func success(enabled: Bool) {
        guard enabled else { return }
        #if os(iOS)
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        #endif
    }

    public static func error(enabled: Bool) {
        guard enabled else { return }
        #if os(iOS)
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.error)
        #endif
    }
}

/// Keeps the iOS screen awake when reading long discussions if enabled in settings.
@MainActor
public enum PlatformScreenAwake {
    public static func setKeepAwake(_ enabled: Bool) {
        #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = enabled
        #endif
    }
}

/// Applies the user's chosen accent color to iOS UIKit windows, TabBars, and switches
/// so dynamic accent changes propagate cleanly across Liquid Glass chrome and pushed screens.
@MainActor
public enum PlatformWindowTint {
    public static func apply(_ color: Color) {
        #if os(iOS)
            let uiColor = UIColor(color)
            UITabBar.appearance().tintColor = uiColor
            UISwitch.appearance().onTintColor = uiColor
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    window.tintColor = uiColor
                }
            }
        #endif
    }
}

/// Switches the iOS Home Screen app icon (supporting Light, Dark, and Tinted variants).
@MainActor
public enum PlatformAppIcon {
    public static var currentIcon: AppSettings.AppIconChoice {
        #if os(iOS)
            AppSettings.AppIconChoice.from(
                systemAlternateIconName: UIApplication.shared.alternateIconName
            )
        #else
            .codeRoll
        #endif
    }

    public static func apply(_ choice: AppSettings.AppIconChoice) async throws {
        #if os(iOS)
            guard UIApplication.shared.supportsAlternateIcons,
                  currentIcon != choice else { return }
            if choice == .codeRoll {
                do {
                    try await UIApplication.shared.setAlternateIconName(nil)
                    if UIApplication.shared.alternateIconName != nil {
                        try await UIApplication.shared
                            .setAlternateIconName(choice.settableAlternateIconName)
                    }
                } catch {
                    try await UIApplication.shared.setAlternateIconName(choice.settableAlternateIconName)
                }
            } else {
                try await UIApplication.shared.setAlternateIconName(choice.settableAlternateIconName)
            }
        #endif
    }
}

/// Clean cross-platform clipboard helper.
@MainActor
public enum PlatformClipboard {
    public static func copy(_ text: String) {
        #if os(iOS)
            UIPasteboard.general.string = text
        #elseif os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

/// Clean cross-platform external URL launcher.
@MainActor
public enum PlatformURLOpener {
    public static func openExternally(_ url: URL) {
        #if os(iOS)
            UIApplication.shared.open(url)
        #elseif os(macOS)
            NSWorkspace.shared.open(url)
        #endif
    }

    /// Opens iOS Settings directly to Safari Extensions (using `SFSafariSettings` on iOS 26.2+,
    /// falling back to Safari Settings on earlier iOS versions).
    public static func openSafariExtensionSettings() {
        #if os(iOS)
            let extensionID = resolvedSafariExtensionIdentifier()
            if #available(iOS 26.2, *) {
                SFSafariSettings.openExtensionsSettings(forIdentifiers: [extensionID]) { error in
                    guard error != nil else { return }
                    openSafariSettingsFallback()
                }
            } else {
                openSafariSettingsFallback()
            }
        #endif
    }

    #if os(iOS)
        private static func resolvedSafariExtensionIdentifier() -> String {
            if let plugInsURL = Bundle.main.builtInPlugInsURL,
               let urls = try? FileManager.default.contentsOfDirectory(
                   at: plugInsURL,
                   includingPropertiesForKeys: nil
               )
            {
                for url in urls where url.pathExtension == "appex" {
                    if let extBundle = Bundle(url: url),
                       let info = extBundle.infoDictionary?["NSExtension"] as? [String: Any],
                       let point = info["NSExtensionPointIdentifier"] as? String,
                       point == "com.apple.Safari.web-extension",
                       let id = extBundle.bundleIdentifier
                    {
                        return id
                    }
                }
            }
            let baseID = Bundle.main.bundleIdentifier ?? "com.toilethacker.ios"
            return "\(baseID).safari"
        }

        private static func openSafariSettingsFallback() {
            let candidates = [
                "App-Prefs:com.apple.mobilesafari",
                "App-Prefs:SAFARI&path=WEB_EXTENSIONS",
                "App-Prefs:SAFARI",
                UIApplication.openSettingsURLString,
            ]
            openFirstAvailable(candidates, index: 0)
        }

        private static func openFirstAvailable(_ urls: [String], index: Int) {
            guard index < urls.count, let url = URL(string: urls[index]) else { return }
            UIApplication.shared.open(url) { success in
                if !success {
                    openFirstAvailable(urls, index: index + 1)
                }
            }
        }
    #endif
}

/// Presents the native iOS share sheet cleanly from the topmost view controller
/// (so list cells don't need heavy per-row `ShareLink` views during 120fps scrolling).
@MainActor
public enum PlatformShare {
    public static func present(url: URL, from sourceView: AnyObject? = nil) {
        #if os(iOS)
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard
                let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
                let root = scene.keyWindow?.rootViewController ?? scene.windows.first?.rootViewController
            else { return }
            var top = root
            while let presented = top.presentedViewController {
                top = presented
            }
            let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                if let anchor = sourceView as? UIView {
                    popover.sourceView = anchor
                    popover.sourceRect = anchor.bounds
                } else {
                    popover.sourceView = top.view
                    popover.sourceRect = CGRect(
                        x: top.view.bounds.midX,
                        y: top.view.bounds.midY,
                        width: 0,
                        height: 0
                    )
                    popover.permittedArrowDirections = []
                }
            }
            top.present(activity, animated: true)
        #elseif os(macOS)
            PlatformClipboard.copy(url.absoluteString)
        #endif
    }
}

/// Wrapper for presenting URLs in SwiftUI sheets.
public struct IdentifiableURL: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public let url: URL
    public let entersReader: Bool
    public let barCollapsingEnabled: Bool

    public init(url: URL, entersReader: Bool, barCollapsingEnabled: Bool = true) {
        self.url = url
        self.entersReader = entersReader
        self.barCollapsingEnabled = barCollapsingEnabled
    }
}

#if os(iOS)
    /// Native `SFSafariViewController` bridge with Reader Mode, bar collapsing, & custom accent tint.
    public struct InAppBrowserView: UIViewControllerRepresentable {
        public let url: URL
        public let entersReader: Bool
        public let barCollapsingEnabled: Bool
        public let accentColor: Color

        public init(
            url: URL,
            entersReader: Bool,
            barCollapsingEnabled: Bool = true,
            accentColor: Color
        ) {
            self.url = url
            self.entersReader = entersReader
            self.barCollapsingEnabled = barCollapsingEnabled
            self.accentColor = accentColor
        }

        public func makeUIViewController(context: Context) -> SFSafariViewController {
            let config = SFSafariViewController.Configuration()
            config.entersReaderIfAvailable = entersReader
            config.barCollapsingEnabled = barCollapsingEnabled
            let vc = SFSafariViewController(url: url, configuration: config)
            vc.preferredControlTintColor = UIColor(accentColor)
            vc.dismissButtonStyle = .done
            return vc
        }

        public func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
    }
#else
    /// macOS preview fallback view for in-app browser presentation.
    public struct InAppBrowserView: View {
        public let url: URL
        public let entersReader: Bool
        public let barCollapsingEnabled: Bool
        public let accentColor: Color

        public init(
            url: URL,
            entersReader: Bool,
            barCollapsingEnabled: Bool = true,
            accentColor: Color
        ) {
            self.url = url
            self.entersReader = entersReader
            self.barCollapsingEnabled = barCollapsingEnabled
            self.accentColor = accentColor
        }

        public var body: some View {
            VStack(spacing: 16) {
                Image(systemName: "safari")
                    .font(.system(size: 36))
                    .foregroundStyle(accentColor)
                Text(url.absoluteString)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                Button("Open in Default Browser") {
                    PlatformURLOpener.openExternally(url)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(32)
        }
    }
#endif
