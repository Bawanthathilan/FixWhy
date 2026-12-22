import AppKit
import SwiftUI

/// Colors and controls used on every screen.
enum Theme {
    static let panel = color(0xFFFFFF, 0x18211D)
    static let tray = color(0xEFF4F1, 0x202C26)
    static let chip = color(0xDCE6E0, 0x33433B)
    static let selected = color(0xD2DFD8, 0x33433B)
    static let ink = color(0x14211B, 0xEEF4F0)
    static let soft = color(0x52635A, 0xA9BAB0)
    static let line = color(0x82958A, 0x6F8479)
    static let old = color(0xB3261E, 0xFF9A8F)
    static let mark = color(0xFFE48F, 0x574A1C)
    static let action = color(0x125C45, 0xFFD65C)
    static let onAction = color(0xFFFFFF, 0x18211D)

    private static func color(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

struct FilledButton: ButtonStyle {
    enum Kind { case primary, secondary, quiet, danger }
    var kind = Kind.secondary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .quiet || kind == .danger ? 12 : 16)
            .padding(.vertical, 9)
            .background(background, in: .rect(cornerRadius: 8))
            .contentShape(.rect(cornerRadius: 8))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Theme.onAction
        case .secondary: Theme.ink
        case .quiet: Theme.soft
        case .danger: Theme.old
        }
    }

    private var background: Color {
        switch kind {
        case .primary: Theme.action
        case .secondary: Theme.chip
        case .quiet, .danger: .clear
        }
    }
}

extension ButtonStyle where Self == FilledButton {
    static func filled(_ kind: FilledButton.Kind) -> FilledButton { FilledButton(kind: kind) }
}

struct IconButton: View {
    var title: String
    var icon: String
    var filled = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(filled ? Theme.ink : Theme.soft)
                .frame(width: 32, height: filled ? 28 : 32)
                .background(filled ? Theme.chip : .clear, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}

extension View {
    func field(focused: Bool = false) -> some View {
        background(Theme.panel, in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Theme.action : Theme.line, lineWidth: focused ? 2 : 1) }
    }
}
