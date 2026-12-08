import SwiftUI
import UIKit

/// "Porcelæn": lys baggrund, hvide kort med bløde skygger, dyb marineblå accent,
/// overskrifter med fødder (New York) og tynde tal.
enum T {
    static let bg = dynamic(0xF4F4F2, 0x0B0B0C)
    /// Kortenes baggrund.
    static let card = dynamic(0xFFFFFF, 0x161618)
    static let ink = dynamic(0x121417, 0xF2F2F0)
    static let onInk = dynamic(0xFFFFFF, 0x0B0B0C)
    static let muted = dynamic(0x6A6F78, 0x9C9C9C)
    static let line = dynamic(0xE3E3DF, 0x2A2A2A)
    static let hair = dynamic(0xECECE9, 0x232326)
    /// Accentfarven (marineblå). Navnet er beholdt fra det første design.
    static let blue = dynamic(0x1F2A44, 0xA9B8E3)
    /// Tekst på accentfarven.
    static let onAccent = dynamic(0xFFFFFF, 0x0B0B0C)
    static let red = dynamic(0xB3261E, 0xFF6B6B)
    static let wash = dynamic(0xEBEBE7, 0x1E1E21)
    static let green = dynamic(0x2F6B4F, 0x6FCF97)
    static let amber = dynamic(0xA8650A, 0xFFB547)

    static let maxWidth: CGFloat = 540

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            uiColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Typografi

extension View {
    /// .display
    func displayStyle(_ size: CGFloat = 38) -> some View {
        font(.system(size: size, weight: .regular, design: .serif))
            .tracking(-size * 0.015)
            .foregroundStyle(T.ink)
    }

    /// .lead
    func leadStyle() -> some View {
        font(.system(size: 15)).foregroundStyle(T.muted)
    }

    /// .small .muted
    func smallMuted() -> some View {
        font(.system(size: 13)).foregroundStyle(T.muted)
    }
}

/// h2
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(T.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Et hvidt kort med afrundede hjørner og en blød skygge.
struct Sec<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(T.card)
                .shadow(color: Color.black.opacity(0.05), radius: 16, x: 0, y: 6)
        )
        .padding(.top, 14)
    }
}

/// Valgknapper som piller: den valgte er en hvid pille på en lys baggrund.
struct PillSegments: View {
    let labels: [String]
    let selected: Int?
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                let on = selected == i
                Button {
                    onSelect(i)
                } label: {
                    Text(label)
                        .font(.system(size: 13, weight: on ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(on ? T.ink : T.muted)
                        .background {
                            if on {
                                Capsule()
                                    .fill(T.card)
                                    .shadow(color: Color.black.opacity(0.08), radius: 3, x: 0, y: 1)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle())
            }
        }
        .padding(4)
        .background(Capsule().fill(T.wash))
        .animation(.easeOut(duration: 0.18), value: selected)
    }
}

// MARK: - Knapper

/// .btn og .btn.o
struct BlockButtonStyle: ButtonStyle {
    var outline = false
    var small = false
    var fill: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        let base = fill ?? T.blue
        configuration.label
            .font(.system(size: small ? 14 : 16, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: small ? 44 : 54)
            .foregroundStyle(outline ? T.ink : (fill == nil ? T.onAccent : Color.white))
            .background(Capsule().fill(outline ? (configuration.isPressed ? T.wash : Color.clear) : base))
            .overlay(Capsule().strokeBorder(outline ? T.line : Color.clear, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// .btn.link
struct TextLinkStyle: ButtonStyle {
    var color: Color = T.blue
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(color)
            .padding(.vertical, 12)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Knapper der skalerer ved tryk (chips, segmenter, ✓).
struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Tastatur

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
