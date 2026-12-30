import SwiftUI
import AppKit

/// Fallacy Gamer HUD semantic tokens — fusing aut-o-MATIC's matte dark-asphalt Bauhaus cards
/// with Frameworthy's Liquid Glass navigation chrome and WCAG AA status chips.
enum FLColor {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return nsColor(isDark ? dark : light)
        })
    }

    static func dynamicRGBA(
        light: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }

    private static func nsColor(_ hex: UInt32) -> NSColor {
        NSColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    // MARK: Bauhaus Asphalt HUD Surfaces
    /// Root canvas: #ECEEF0 (Light) / #141619 (Dark asphalt).
    static let canvas = dynamic(light: 0xECEEF0, dark: 0x141619)
    /// Recessed telemetry wells & strips: #E3E6EA (Light) / #0E1013 (Dark).
    static let canvasRecessed = dynamic(light: 0xE3E6EA, dark: 0x0E1013)
    /// Solid content card surface: #FFFFFF (Light) / #1E2228 (Dark).
    static let cardSurface = dynamic(light: 0xFFFFFF, dark: 0x1E2228)
    /// Elevated rows & interactive pills: #F7F8FA (Light) / #262B32 (Dark).
    static let cardElevated = dynamic(light: 0xF7F8FA, dark: 0x262B32)
    /// Opaque fallback for Reduce Transparency chrome.
    static let glassSolid = dynamic(light: 0xF4F6F8, dark: 0x181C22)

    /// Crisp 1 px HUD hairline.
    static let hairline = dynamicRGBA(
        light: (20 / 255, 22 / 255, 25 / 255, 0.10),
        dark: (1, 1, 1, 0.09)
    )
    static let hairlineHighContrast = dynamicRGBA(
        light: (20 / 255, 22 / 255, 25 / 255, 0.42),
        dark: (1, 1, 1, 0.45)
    )

    // MARK: Typography
    static let textPrimary = dynamic(light: 0x1D1D1F, dark: 0xEEF2F6)
    static let textSecondary = dynamic(light: 0x5C6470, dark: 0x9BA5B2)
    static let textMuted = dynamic(light: 0x767E8A, dark: 0x6E7885)

    // MARK: HUD Brand & Calibration Accents
    static let accentFill = dynamic(light: 0x00B5AD, dark: 0x33C2BA)
    static let accentOn = dynamic(light: 0x1D1D1F, dark: 0x080A0C)
    static let accentText = dynamic(light: 0x00736E, dark: 0x33C2BA)
    static let accentTint = dynamicRGBA(
        light: (0 / 255, 181 / 255, 173 / 255, 0.18),
        dark: (51 / 255, 194 / 255, 186 / 255, 0.18)
    )
    static let touringBlue = dynamic(light: 0x1E6FA8, dark: 0x3B8FC4)
    static let markerAmber = dynamic(light: 0xB86E00, dark: 0xE8A838)

    // MARK: WCAG AA Status Chips
    static let statusReady = dynamic(light: 0x1F6B40, dark: 0x4CC08A)
    static let statusReadyFill = dynamic(light: 0xE6F2EB, dark: 0x1D332B)

    static let statusWarn = dynamic(light: 0x8A5208, dark: 0xE8A838)
    static let statusWarnFill = dynamic(light: 0xFAF0E6, dark: 0x382D1F)

    static let statusBlocked = dynamic(light: 0xB3261F, dark: 0xF2706B)
    static let statusBlockedFill = dynamic(light: 0xFAE7E5, dark: 0x3A2225)

    static let statusNeutral = dynamic(light: 0x5C6470, dark: 0xA6AEB8)
    static let statusNeutralFill = dynamic(light: 0xEAECEF, dark: 0x262B32)
}

enum FLStatusTone {
    case ready
    case warn
    case blocked
    case accent
    case neutral

    var foreground: Color {
        switch self {
        case .ready: FLColor.statusReady
        case .warn: FLColor.statusWarn
        case .blocked: FLColor.statusBlocked
        case .accent: FLColor.accentText
        case .neutral: FLColor.statusNeutral
        }
    }

    var background: Color {
        switch self {
        case .ready: FLColor.statusReadyFill
        case .warn: FLColor.statusWarnFill
        case .blocked: FLColor.statusBlockedFill
        case .accent: FLColor.accentTint
        case .neutral: FLColor.statusNeutralFill
        }
    }
}

struct FLStatusChip: View {
    let label: String
    let systemImage: String?
    let tone: FLStatusTone

    init(_ label: String, systemImage: String? = nil, tone: FLStatusTone) {
        self.label = label
        self.systemImage = systemImage
        self.tone = tone
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(label)
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(tone.background, in: Capsule())
        .overlay(Capsule().strokeBorder(tone.foreground.opacity(0.28), lineWidth: 0.75))
        .flSingleLine()
    }
}

struct FLCardSurface: ViewModifier {
    var radius: CGFloat = 14
    var fill: Color = FLColor.cardSurface
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var isHighContrast: Bool {
        contrast == .increased || reduceTransparency
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay(
                shape.strokeBorder(
                    isHighContrast ? FLColor.hairlineHighContrast : FLColor.hairline,
                    lineWidth: isHighContrast ? 1.5 : 1
                )
            )
    }
}

/// Liquid Glass chrome strictly for navigation rail & floating HUD bars,
/// with automatic opaque fallback under Reduce Transparency.
struct FLChromeGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(FLColor.glassSolid, in: shape)
                .overlay(shape.strokeBorder(FLColor.hairlineHighContrast, lineWidth: 1))
        } else {
            content
                .glassEffect(.regular, in: shape)
        }
    }
}

extension View {
    func flCard(cornerRadius: CGFloat = 14, fill: Color = FLColor.cardSurface) -> some View {
        modifier(FLCardSurface(radius: cornerRadius, fill: fill))
    }

    func flWell(cornerRadius: CGFloat = 10) -> some View {
        modifier(FLCardSurface(radius: cornerRadius, fill: FLColor.canvasRecessed))
    }

    func flChromeGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(FLChromeGlass(shape: shape))
    }

    func flSingleLine() -> some View {
        lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }
}

extension Text {
    func flNumeric() -> Text {
        monospacedDigit()
    }
}
