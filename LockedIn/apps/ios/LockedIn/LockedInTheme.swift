import CoreText
import SwiftUI
import UIKit

enum LockedInTheme {
    static let canvas = adaptive(0xfcfaf7, 0x1c1625)
    static let paper = adaptive(0xffffff, 0x282033)
    static let ink = adaptive(0x21192d, 0xf9f1ff)
    static let muted = adaptive(0x63586d, 0xcfc2da)
    static let accent = adaptive(0x38284e, 0xdcccfb)
    static let blush = adaptive(0xeee8fb, 0x342842)
    static let peach = adaptive(0xf5d9cc, 0x482e39)
    static let rule = adaptive(0xe8e0ed, 0x51455e)
    static let action = Color(uiColor: swatch(0x38284e))

    private static let registerFonts: Void = {
        for name in ["Fraunces", "Manrope"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Typography") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    static func title(_ size: CGFloat = 34, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        _ = registerFonts
        return .custom("Fraunces-SemiBold", size: size, relativeTo: style)
    }

    static func text(_ size: CGFloat = 16, relativeTo style: Font.TextStyle = .body, strong: Bool = false) -> Font {
        _ = registerFonts
        return .custom(strong ? "Manrope-SemiBold" : "Manrope-Regular", size: size, relativeTo: style)
    }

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
                .font(LockedInTheme.title(24, relativeTo: .title2))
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
        .font(LockedInTheme.text())
    }
}

struct LockedInPrimary: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LockedInTheme.text(strong: true))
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
    func lockedInCard(surface: Color = LockedInTheme.paper) -> some View {
        self.padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(surface, in: .rect(cornerRadius: 20))
    }
}
