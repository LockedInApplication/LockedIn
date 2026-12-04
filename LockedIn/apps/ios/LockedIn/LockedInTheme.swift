import SwiftUI
import UIKit

enum LockedInTheme {
    static let canvas = adaptive(0xfbf4ee, 0x211719)
    static let paper = adaptive(0xfffaf6, 0x2e2022)
    static let ink = adaptive(0x2a1a1c, 0xfff1e8)
    static let muted = adaptive(0x735b5e, 0xd5b7ba)
    static let accent = adaptive(0x8a2f3e, 0xf7adb9)
    static let blush = adaptive(0xf3dcd5, 0x492a31)
    static let rule = adaptive(0xead8cf, 0x60444a)
    static let action = Color(uiColor: swatch(0x8a2f3e))

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { traits in swatch(traits.userInterfaceStyle == .dark ? dark : light) })
    }

    private static func swatch(_ hex: Int) -> UIColor {
        UIColor(red: Double((hex >> 16) & 255) / 255,
                green: Double((hex >> 8) & 255) / 255,
                blue: Double(hex & 255) / 255, alpha: 1)
    }
}

struct LockedInRings: View {
    var body: some View {
        HStack(spacing: -7) {
            Circle().strokeBorder(LockedInTheme.ink, lineWidth: 2).frame(width: 19, height: 19)
            Circle().strokeBorder(LockedInTheme.accent, lineWidth: 2).frame(width: 19, height: 19)
        }
        .accessibilityHidden(true)
    }
}

struct LockedInWordmark: View {
    var body: some View {
        HStack(spacing: 10) {
            LockedInRings()
            (Text("Locked") + Text("In").italic().foregroundColor(LockedInTheme.accent))
                .font(.system(.title2, design: .serif))
        }
        .foregroundStyle(LockedInTheme.ink)
        .accessibilityLabel("LockedIn")
    }
}

struct WorkspacePage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(LockedInTheme.canvas.ignoresSafeArea())
        .foregroundStyle(LockedInTheme.ink)
    }
}

struct LockedInPrimary: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 18)
            .padding(.vertical, 3)
            .background(LockedInTheme.action, in: .rect(cornerRadius: 18))
            .opacity(!isEnabled ? 0.52 : configuration.isPressed ? 0.82 : 1)
    }
}

extension View {
    func lockedInCard() -> some View {
        self.padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LockedInTheme.paper, in: .rect(cornerRadius: 23))
            .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(LockedInTheme.rule).allowsHitTesting(false))
    }
}
