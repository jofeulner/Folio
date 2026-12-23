import AppKit
import FolioCore
import SwiftUI

/// Warm grays and muted colors, each for light and dark mode.
enum Theme {
    static let text = dynamic(0x37352F, 0xD4D4D4)
    static let secondaryText = dynamic(0x787774, 0x9B9B9B)
    static let placeholder = dynamic(0xACABA9, 0x5F5F5F)
    static let page = dynamic(0xFFFFFF, 0x191919)
    static let sidebar = dynamic(0xF7F7F5, 0x202020)
    static let popup = dynamic(0xFFFFFF, 0x252525)
    static let hover = dynamic(0xEFEFED, 0x2C2C2C)
    static let selected = dynamic(0xE8E8E6, 0x333333)
    static let line = dynamic(0xE9E9E7, 0x373737)
    static let accent = dynamic(0x2383E2, 0x2383E2)
    static let codeText = dynamic(0xC4443E, 0xEB5757)
    static let codeBackground = dynamic(0xF1F1EF, 0x2F2F2F)

    static let columnWidth: CGFloat = 708
    /// Space to the left of the text for the plus button and the grip.
    static let gutter: CGFloat = 54
    static let indent: CGFloat = 26

    static func text(_ color: BlockColor) -> NSColor {
        switch color {
        case .gray: dynamic(0x787774, 0x9B9B9B)
        case .brown: dynamic(0x9F6B53, 0xBA856F)
        case .orange: dynamic(0xD9730D, 0xC77D48)
        case .yellow: dynamic(0xCB912F, 0xCA9849)
        case .green: dynamic(0x448361, 0x529E72)
        case .blue: dynamic(0x337EA9, 0x5E87C9)
        case .purple: dynamic(0x9065B0, 0x9D68D3)
        case .pink: dynamic(0xC14C8A, 0xD15796)
        case .red: dynamic(0xD44C47, 0xDF5452)
        }
    }

    static func background(_ color: BlockColor) -> NSColor {
        switch color {
        case .gray: dynamic(0xF1F1EF, 0x2F2F2F)
        case .brown: dynamic(0xF4EEEE, 0x4A3228)
        case .orange: dynamic(0xFBECDD, 0x5C3B23)
        case .yellow: dynamic(0xFBF3DB, 0x564328)
        case .green: dynamic(0xEDF3EC, 0x243D30)
        case .blue: dynamic(0xE7F3F8, 0x143A4E)
        case .purple: dynamic(0xF6F3F9, 0x3C2D49)
        case .pink: dynamic(0xFAF1F5, 0x4E2C3C)
        case .red: dynamic(0xFDEBEC, 0x522E2A)
        }
    }

    static func syntax(_ kind: SyntaxToken.Kind) -> NSColor {
        switch kind {
        case .comment: dynamic(0x6E7781, 0x8B949E)
        case .string: dynamic(0x2F7D4F, 0x8CC99B)
        case .number: dynamic(0xA8590F, 0xE0A46C)
        case .keyword: dynamic(0xB0307A, 0xF08DC0)
        case .type: dynamic(0x7A4DB8, 0xBFA0F0)
        case .function: dynamic(0x1F6FB5, 0x7DB7EE)
        case .property: dynamic(0x12748A, 0x74C5D6)
        }
    }

    /// Names of the built-in covers. They are stored in page files and must therefore stay stable.
    static let covers = ["sunset", "ocean", "forest", "lavender", "sand", "graphite", "rose", "sky"]

    static func cover(_ name: String) -> LinearGradient {
        let colors: [UInt32] = switch name {
        case "sunset": [0xF6B98B, 0xE27D7D, 0x9B6BA8]
        case "ocean": [0x7FC4D6, 0x3F7FA8, 0x27496D]
        case "forest": [0xB5CFA5, 0x6C9A7B, 0x3B6353]
        case "lavender": [0xE3D7F2, 0xB59FD9, 0x8A79BD]
        case "sand": [0xF3E5CF, 0xDDC29B, 0xBC9A72]
        case "rose": [0xF9DCE2, 0xE9A6B8, 0xC9758F]
        case "sky": [0xE3F0FA, 0xB2D4F0, 0x86AFDC]
        default: [0xD5D5D3, 0x9E9E9B, 0x6B6B69]
        }
        return LinearGradient(colors: colors.map { Color(nsColor: rgb($0)) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private static func rgb(_ value: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1
        )
    }

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { rgb($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) }
    }
}

extension ShapeStyle where Self == Color {
    static func theme(_ color: NSColor) -> Color { Color(nsColor: color) }
}

/// Row or icon button that turns gray on hover.
struct HoverButtonStyle: ButtonStyle {
    var isSelected = false
    var padding: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View { Content(configuration: configuration, style: self) }

    private struct Content: View {
        let configuration: Configuration
        let style: HoverButtonStyle
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .padding(style.padding)
                .background(background, in: .rect(cornerRadius: 5))
                .contentShape(.rect)
                .onHover { isHovering = $0 }
        }

        private var background: Color {
            if style.isSelected || configuration.isPressed { return .theme(Theme.selected) }
            return isHovering ? .theme(Theme.hover) : .clear
        }
    }
}

extension View {
    /// Floating surface for menus and the format bar.
    func popupSurface() -> some View {
        background(.theme(Theme.popup), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(.theme(Theme.line)) }
            .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
    }
}
