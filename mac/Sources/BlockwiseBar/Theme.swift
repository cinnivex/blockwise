import AppKit
import BlockwiseCore
import SwiftUI

/// "Calm focus" brand colors, matching the website's globals.css.
enum Theme {
    /// Clay accent: #a24f30 in light mode, #e08a66 in dark mode.
    static let accent = Color(nsColor: adaptive(light: "#a24f30", dark: "#e08a66"))
    /// Text on the accent: white in light mode, warm charcoal in dark mode (both AA).
    static let onAccent = Color(nsColor: adaptive(light: "#ffffff", dark: "#1d1915"))
    static let subtleFill = Color(nsColor: adaptive(light: "#efe8de", dark: "#332c26"))
    static let border = Color(nsColor: adaptive(light: "#e6ddd1", dark: "#3a332c"))

    static func adaptive(light: String, dark: String) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return nsColor(hex: isDark ? dark : light)
        }
    }

    static func nsColor(hex: String) -> NSColor {
        guard let c = hexRGB(hex) else { return .systemGray }
        return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
    }

    static func color(hex: String) -> Color { Color(nsColor: nsColor(hex: hex)) }

    /// The three-bar brand mark, as a menu bar template image (follows light/dark).
    static func menuBarMark() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 4, height: 11), xRadius: 2, yRadius: 2).fill()
            NSBezierPath(roundedRect: NSRect(x: 7, y: 2, width: 4, height: 14), xRadius: 2, yRadius: 2).fill()
            NSBezierPath(roundedRect: NSRect(x: 12, y: 2, width: 4, height: 8), xRadius: 2, yRadius: 2).fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Blockwise"
        return img
    }
}

/// The brand mark in color, for the popover header.
struct LogoMark: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            Capsule().fill(Theme.color(hex: "#4f7a55")).frame(width: 5, height: 13)
            Capsule().fill(Theme.color(hex: "#a2512f")).frame(width: 5, height: 17)
            Capsule().fill(Theme.color(hex: "#6c5d9c")).frame(width: 5, height: 10)
        }
        .accessibilityHidden(true)
    }
}

/// Pill-shaped buttons in the Calm focus style.
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        PillButton(configuration: configuration, prominent: prominent, fullWidth: fullWidth)
    }

    private struct PillButton: View {
        let configuration: ButtonStyle.Configuration
        let prominent: Bool
        let fullWidth: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .foregroundStyle(prominent ? Theme.onAccent : Color.primary)
                .background(
                    Capsule().fill(prominent ? Theme.accent : Color.clear)
                )
                .overlay(
                    Capsule().strokeBorder(prominent ? Color.clear : Theme.border, lineWidth: 1)
                )
                .contentShape(Capsule())
                .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
        }
    }
}
