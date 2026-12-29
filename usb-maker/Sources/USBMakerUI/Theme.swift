import AppKit
import CoreText
import SwiftUI

/// The BMC+ OS look, taken from the design board.
public enum Theme {
    static let ink = Color(red: 0.957, green: 0.965, blue: 0.980)
    static let quiet = Color(red: 0.675, green: 0.710, blue: 0.773)
    static let line = Color.white.opacity(0.11)
    static let blue = Color(red: 0.129, green: 0.408, blue: 0.922)
    static let brightBlue = Color(red: 0.549, green: 0.753, blue: 1.0)
    static let platinum = Color(red: 0.875, green: 0.898, blue: 0.937)
    static let onPlatinum = Color(red: 0.027, green: 0.063, blue: 0.122)
    static let panel = Color(red: 0.055, green: 0.078, blue: 0.129)

    /// Where fonts and pictures are. The app keeps them in its own bundle.
    public static var resources: URL? = Bundle.main.resourceURL

    public static func registerFonts() {
        for weight in ["Regular", "Medium", "SemiBold"] {
            guard let url = resources?.appendingPathComponent("Geist-\(weight).ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func font(_ size: CGFloat, _ weight: String = "Regular") -> Font { .custom("Geist-\(weight)", size: size) }

    static func picture(_ name: String) -> Image {
        guard let url = resources?.appendingPathComponent(name), let image = NSImage(contentsOf: url) else {
            return Image(systemName: "plus")
        }
        return Image(nsImage: image)
    }
}

struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(15, "SemiBold"))
            .foregroundStyle(isEnabled ? Theme.onPlatinum : Theme.quiet)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isEnabled ? Theme.platinum : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .contentShape(Rectangle())
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(15, "Medium"))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Color.white.opacity(configuration.isPressed ? 0.15 : 0.08),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct LinkButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(13, "Medium"))
            .foregroundStyle(Theme.brightBlue)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// Keeps a row's own colors, where the plain style would dim a disabled row.
struct RowButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
