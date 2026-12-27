import SwiftUI
import PolyCore

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r, g, b: Double
        switch clean.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        default:
            r = 0.05; g = 0.58; b = 0.53
        }
        self.init(red: r, green: g, blue: b)
    }

    // Pure OLED black design tokens
    static let polyBG = Color.black
    static let polyCard = Color(hex: "09090B")
    static let polyChip = Color(hex: "141418")
    static let polyLine = Color(hex: "1E1E26")
    static let polyTrack = Color(hex: "22222A")
    static let polyAccent = Color(hex: "5EEAD4")
    static let polyButton = Color(hex: "0D9488")
    static let polyButtonHi = Color(hex: "14B8A6")
    static let polySoft = Color(hex: "06282A")
    static let polyMuted = Color(hex: "8E929E")
    static let polyGood = Color(hex: "34D399")
    static let polyWarn = Color(hex: "FBBF24")
    static let polyBad = Color(hex: "FB7185")
    static let polyButtonInk = Color(hex: "021414")
}

struct OLEDCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var fill: Color = .polyCard
    var border: Color = .polyLine

    func body(content: Content) -> some View {
        content
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: 0.5)
            )
    }
}

extension View {
    func oledCard(cornerRadius: CGFloat = 20, fill: Color = .polyCard, border: Color = .polyLine) -> some View {
        modifier(OLEDCardModifier(cornerRadius: cornerRadius, fill: fill, border: border))
    }
}

struct PolyButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary, destructive }
    var variant: Variant = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 16)
            .foregroundStyle(foreground)
            .background(background)
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.72), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch variant {
        case .primary: return .polyButtonInk
        case .secondary: return .white
        case .destructive: return .polyBad
        }
    }

    @ViewBuilder
    private var background: some View {
        switch variant {
        case .primary:
            LinearGradient(colors: [.polyButtonHi, .polyButton], startPoint: .top, endPoint: .bottom)
        case .secondary:
            Color.polyChip
        case .destructive:
            Color.polyChip
        }
    }
}

struct IconBadge: View {
    let systemName: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
    }
}

struct QuotaPill: View {
    enum Tone { case neutral, accent, good, warn, bad }
    let text: String
    var tone: Tone = .neutral

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bg)
            .clipShape(Capsule())
    }

    private var fg: Color {
        switch tone {
        case .neutral: return .polyMuted
        case .accent: return .polyAccent
        case .good: return .polyGood
        case .warn: return .polyWarn
        case .bad: return .polyBad
        }
    }

    private var bg: Color {
        switch tone {
        case .neutral: return .polyChip
        case .accent: return .polySoft
        case .good: return .polyGood.opacity(0.14)
        case .warn: return .polyWarn.opacity(0.14)
        case .bad: return .polyBad.opacity(0.15)
        }
    }
}

struct QuotaBar: View {
    let fraction: Double
    var tone: QuotaPill.Tone = .accent
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.polyTrack)
                Capsule()
                    .fill(barFill)
                    .frame(width: max(fraction > 0 ? 6 : 0, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
    }

    private var barFill: AnyShapeStyle {
        switch tone {
        case .warn: return AnyShapeStyle(Color.polyWarn)
        case .bad: return AnyShapeStyle(Color.polyBad)
        default: return AnyShapeStyle(LinearGradient(colors: [.polyButton, .polyAccent], startPoint: .leading, endPoint: .trailing))
        }
    }
}

struct AppIconView: View {
    let urlString: String
    let fallbackName: String
    var size: CGFloat = 52
    var tintHex: String = "0D9488"

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
        )
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: tintHex), Color(hex: "06282A")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text(String(fallbackName.prefix(1)).uppercased())
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}

struct ExpiryRingIcon: View {
    let app: InstalledApp
    var size: CGFloat = 46

    private var ringColor: Color {
        if app.isExpired { return .polyBad }
        if app.isExpiringSoon { return .polyWarn }
        return .polyGood
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .stroke(Color.polyTrack, lineWidth: 2.5)
                .frame(width: size + 8, height: size + 8)
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .trim(from: 0, to: max(0.04, app.lifeFraction))
                .stroke(ringColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: size + 8, height: size + 8)
            AppIconView(urlString: app.iconURL, fallbackName: app.name, size: size)
        }
    }
}

struct SectionHeaderLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(Color.polyMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 2)
    }
}

struct ToastBanner: View {
    let message: String
    let isError: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? Color.polyBad : Color.polyGood)
            Text(message)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .oledCard(cornerRadius: 22, fill: Color(hex: "0D0D11"), border: isError ? Color.polyBad.opacity(0.4) : Color.polyAccent.opacity(0.35))
        .padding(.horizontal, 20)
    }
}
