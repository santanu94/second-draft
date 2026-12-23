import AppKit
import SwiftUI

// Shared colors keep the SwiftUI chrome and AppKit reader consistent in both appearances.
enum ReviewPalette {
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        }
    }

    static let accent = adaptive(0x4869C3, 0x92ADFF)
    static let primary = adaptive(0x3554A6, 0x4A6AD0)
    static let ink = adaptive(0x252A38, 0xE8EAF0)
    static let secondary = adaptive(0x646D7C, 0xA2AAB8)
    static let muted = adaptive(0x7E8796, 0x8C96AA)
    static let panel = adaptive(0xF4F5F8, 0x1E2129)
    static let surface = adaptive(0xFFFFFF, 0x272B35)
    static let paper = adaptive(0xFDFCF9, 0x22252D)
    static let line = adaptive(0xE1E4EB, 0x383D49)
    static let selection = adaptive(0xE8EEFF, 0x343F60)
    static let annotation = adaptive(0xF9E6AD, 0x5C4A24)
    static let annotationEdge = adaptive(0xCA982E, 0xD5A94E)
    static let passage = adaptive(0xE8EEFF, 0x303C59)
    static let spokenWord = adaptive(0xC3D3FF, 0x4B6195)

    static var tint: Color { Color(nsColor: accent) }
    static var action: Color { Color(nsColor: primary) }
    static var text: Color { Color(nsColor: ink) }
    static var subtle: Color { Color(nsColor: secondary) }
    static var quiet: Color { Color(nsColor: muted) }
    static var chrome: Color { Color(nsColor: panel) }
    static var card: Color { Color(nsColor: surface) }
    static var page: Color { Color(nsColor: paper) }
    static var border: Color { Color(nsColor: line) }
    static var selected: Color { Color(nsColor: selection) }
    static var noteEdge: Color { Color(nsColor: annotationEdge) }
}

struct DraftMark: View {
    var size: CGFloat = 29
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27).fill(ReviewPalette.action)
            Image(systemName: "text.quote")
                .font(.system(size: size * 0.49, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ReviewButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet, selected }
    var kind: Kind = .quiet
    var horizontal: CGFloat = 11
    var vertical: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration, kind: kind, horizontal: horizontal, vertical: vertical)
    }
    private struct Content: View {
        let configuration: Configuration
        let kind: Kind
        let horizontal: CGFloat
        let vertical: CGFloat
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false
        var foreground: Color {
            switch kind {
            case .primary: return .white
            case .selected: return ReviewPalette.tint
            case .quiet, .secondary: return ReviewPalette.text
            }
        }
        var fill: Color {
            switch kind {
            case .primary: return ReviewPalette.action
            case .secondary: return hovered ? ReviewPalette.selected : ReviewPalette.card
            case .selected: return ReviewPalette.selected
            case .quiet: return hovered ? ReviewPalette.selected : .clear
            }
        }
        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(foreground)
                .padding(.horizontal, horizontal).padding(.vertical, vertical)
                .background(fill, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(kind == .secondary ? ReviewPalette.border : .clear))
                .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.43)
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .onHover { hovered = $0 }
        }
    }
}

struct PanelEmptyState: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 21, weight: .light))
                .foregroundStyle(ReviewPalette.tint)
                .frame(width: 44, height: 44)
                .background(ReviewPalette.selected, in: RoundedRectangle(cornerRadius: 12))
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ReviewPalette.text)
            Text(detail).font(.system(size: 12)).foregroundStyle(ReviewPalette.subtle)
                .multilineTextAlignment(.center).lineSpacing(3)
        }
        .padding(.horizontal, 12).padding(.vertical, 21)
        .frame(maxWidth: .infinity)
    }
}
