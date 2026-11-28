import SwiftUI
import UIKit

// MARK: - Colour tokens (light / dark), straight from the design handoff

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
    static func dyn(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }
}

extension Color {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color { Color(uiColor: .dyn(light, dark)) }
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

enum T {
    static let bg = Color.dyn(0xEDE8DE, 0x151412)
    static let card = Color.dyn(0xFBF9F4, 0x211F1C)
    static let surface = Color.dyn(0xFFFDF9, 0x2A2724)
    static let surface2 = Color.dyn(0xF3EFE6, 0x1E1C19)
    static let line = Color.dyn(0xDDD6C8, 0x3A3630)
    static let line2 = Color.dyn(0xC9C1B1, 0x4D4840)
    static let ink = Color.dyn(0x1F1D1A, 0xECE6DA)
    static let ink2 = Color.dyn(0x4A463F, 0xC8C1B3)
    static let ink3 = Color.dyn(0x6B665D, 0xA39C8F)
    static let accent = Color.dyn(0x2F4A63, 0x9FBAD3)
    static let accentInk = Color.dyn(0x22384C, 0xBFD2E4)
    static let accentTint = Color.dyn(0xDCE4EC, 0x243039)
    static let onAccent = Color.dyn(0xFBF9F4, 0x151412)
    static let success = Color.dyn(0x4E7D5B, 0x86B892)
    static let danger = Color.dyn(0xB23A22, 0xE8795C)
    static let dangerTint = Color.dyn(0xF5DDD5, 0x3D221A)
    static let neutral = Color.dyn(0x6B665D, 0xA39C8F)
    static let frame = Color.dyn(0xE6E0D4, 0x2C2925)
    /// rgba(var(--glass), a)
    static let glass = Color.dyn(0xFFFFFF, 0x2E2B27)
    /// rgba(var(--paper-rgb), a)
    static let paper = Color.dyn(0xFDFBF7, 0x211F1C)
    /// rgba(var(--ink-rgb), a)
    static let inkRGB = Color.dyn(0x1F1D1A, 0xECE6DA)
    static let shadow = Color.dyn(0x3C2D14, 0x000000)
    static let blob1 = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x55341C, alpha: 0.5) : UIColor(hex: 0xF6C6A6, alpha: 0.8) })
    static let blob2 = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x1C4031, alpha: 0.4) : UIColor(hex: 0xB7DFCC, alpha: 0.6) })
    static let blob3 = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: 0x502824, alpha: 0.35) : UIColor(hex: 0xF3C0B8, alpha: 0.5) })
    /// The sketch surface is always paper, even in dark mode.
    static let sketchPaper = UIColor(hex: 0xFBF9F4)

    static let ease = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.3)
}

extension FootageType {
    var color: Color {
        switch self {
        case .interview: return .dyn(0x2F4A63, 0x9FBAD3)
        case .broll: return .dyn(0x4E7D5B, 0x86B892)
        case .archival: return .dyn(0xA57F12, 0xD6B44C)
        case .verite: return .dyn(0xC2621B, 0xE89A5C)
        case .recreation: return .dyn(0x3E7A86, 0x7FC0C9)
        case .graphic: return .dyn(0x6B665D, 0xA39C8F)
        }
    }
}

extension ShotStatus {
    var color: Color {
        switch self {
        case .planned: return T.neutral
        case .captured: return T.success
        case .clearance: return T.danger
        }
    }
}

// MARK: - Type

enum F {
    static func ui(_ size: CGFloat, _ w: Font.Weight = .regular) -> Font {
        let name: String
        switch w {
        case .heavy, .black: name = "HankenGrotesk-ExtraBold"
        case .bold: name = "HankenGrotesk-Bold"
        case .semibold: name = "HankenGrotesk-SemiBold"
        case .medium: name = "HankenGrotesk-Medium"
        default: name = "HankenGrotesk-Regular"
        }
        return .custom(name, fixedSize: size)
    }
    static func mono(_ size: CGFloat, _ w: Font.Weight = .medium) -> Font {
        let name: String
        switch w {
        case .semibold, .bold, .heavy, .black: name = "JetBrainsMono-SemiBold"
        case .medium: name = "JetBrainsMono-Medium"
        default: name = "JetBrainsMono-Regular"
        }
        return .custom(name, fixedSize: size)
    }
    static func serif(_ size: CGFloat, _ w: Font.Weight = .medium, italic: Bool = false) -> Font {
        let name: String
        if italic { name = w == .regular ? "Newsreader-Italic" : "Newsreader-MediumItalic" }
        else {
            switch w {
            case .semibold, .bold: name = "Newsreader-SemiBold"
            case .medium: name = "Newsreader-Medium"
            default: name = "Newsreader-Regular"
            }
        }
        return .custom(name, fixedSize: size)
    }
    static func uiFont(_ name: String, _ size: CGFloat) -> UIFont { UIFont(name: name, size: size) ?? .systemFont(ofSize: size) }
}

// MARK: - Surfaces

struct Glass: ViewModifier {
    var radius: CGFloat
    var tint: Double = 0.42
    var strong = false
    func body(content: Content) -> some View {
        content
            .background {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(T.paper.opacity(tint))
                }
                .overlay(shape.strokeBorder(T.glass.opacity(0.62), lineWidth: 1))
                .overlay(alignment: .top) {
                    // inner top highlight
                    shape.stroke(LinearGradient(colors: [T.glass.opacity(0.75), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.06)), lineWidth: 1)
                }
                .shadow(color: T.shadow.opacity(strong ? 0.2 : 0.07), radius: strong ? 30 : 16, y: strong ? 24 : 12)
            }
    }
}

extension View {
    func glass(_ radius: CGFloat, tint: Double = 0.42, strong: Bool = false) -> some View {
        modifier(Glass(radius: radius, tint: tint, strong: strong))
    }

    /// --shadow token (card)
    func cardShadow() -> some View {
        self
            .shadow(color: T.shadow.opacity(0.05), radius: 1, y: 1)
            .shadow(color: T.shadow.opacity(0.06), radius: 16, y: 12)
    }

    func label11() -> some View {
        self.font(F.ui(11.5, .bold)).tracking(0.92).textCase(.uppercase).foregroundStyle(T.ink3)
    }
}

/// The three soft radial blobs fixed behind everything.
struct Backdrop: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                T.bg
                blob(T.blob1, 680).position(x: -180 + 340, y: -220 + 340)
                blob(T.blob2, 760).position(x: geo.size.width + 240 - 380, y: geo.size.height * 0.16 + 380)
                blob(T.blob3, 600).position(x: geo.size.width * 0.36 + 300, y: geo.size.height + 300 - 300)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
    func blob(_ c: Color, _ d: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [c, c.opacity(0)], center: .center, startRadius: 0, endRadius: d / 2)).frame(width: d, height: d)
    }
}

/// Header logo: the clapperboard mark drawn in code.
struct LogoMark: View {
    var body: some View {
        Canvas { ctx, size in
            let ink = T.ink, bg = T.bg, accent = T.accent
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8), with: .color(ink))
            ctx.stroke(Path(roundedRect: CGRect(x: 7 + 1.25, y: 12 + 1.25, width: 17 - 2.5, height: 11 - 2.5), cornerRadius: 1.5), with: .color(bg), lineWidth: 2.5)
            var c = ctx
            c.translateBy(x: 6, y: 11)
            c.rotate(by: .degrees(-13))
            let r = CGRect(x: 0, y: -4.5, width: 18, height: 4.5)
            c.clip(to: Path(roundedRect: r, cornerRadius: 1.5))
            c.fill(Path(r), with: .color(ink))
            var x: CGFloat = -10
            while x < 26 {
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x + 3, y: 0))
                p.addLine(to: CGPoint(x: x + 3 + 4.5 * 0.7, y: -4.5)); p.addLine(to: CGPoint(x: x + 4.5 * 0.7, y: -4.5))
                c.fill(p, with: .color(accent))
                x += 5
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityLabel("Docboard")
    }
}

/// Rule-of-thirds guide.
struct ThirdsGuide: View {
    var color: Color = T.inkRGB.opacity(0.08)
    var body: some View {
        GeometryReader { g in
            Path { p in
                for f in [1.0 / 3, 2.0 / 3] {
                    p.addRect(CGRect(x: g.size.width * f, y: 0, width: 1, height: g.size.height))
                    p.addRect(CGRect(x: 0, y: g.size.height * f, width: g.size.width, height: 1))
                }
            }
            .fill(color)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Layout metrics (breakpoints from the handoff)

struct Metrics: Equatable {
    var w: CGFloat = 1180
    var h: CGFloat = 820
    var compact: Bool { w < 700 }
    var docked: Bool { w >= 880 && h >= 540 }
    var sbCapable: Bool { w >= 1180 }
    var inspW: CGFloat { w >= 1300 ? 400 : 360 }
    var hb: CGFloat { 44 }
    var hbIn: CGFloat { 40 }
    var hbChip: CGFloat { 42 }
    var titleSize: CGFloat { compact ? 20 : 24 }
    var seqTitleSize: CGFloat { compact ? 26 : 32 }
    var phSize: CGFloat { compact ? 28 : 36 }
    var gridGap: CGFloat { compact ? 10 : 16 }
    var stripH: CGFloat { compact ? 100 : 128 }
    var scriptThumb: CGFloat { compact ? 104 : 136 }
    var mainPadH: CGFloat { compact ? 4 : 10 }
    var mainPadV: CGFloat { compact ? 6 : 8 }
    var showRuntime: Bool { w >= 1000 }
}

extension EnvironmentValues {
    @Entry var metrics = Metrics()
}

// MARK: - Small shared controls

struct IconButton: View {
    var symbol: String
    var size: CGFloat = 44
    var iconSize: CGFloat = 19
    var bordered = false
    var tint: Color = T.ink2
    var hoverTint: Color? = nil
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .regular))
                .frame(width: size, height: size)
                .foregroundStyle(tint)
                .background {
                    if bordered {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.surface)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(T.line2, lineWidth: 1))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(PressStyle())
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
        .help(label)
    }
}

/// Scale-on-press like the prototype's :active styles.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.95
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18), value: configuration.isPressed)
    }
}

struct PrimaryButton: View {
    var symbol: String
    var title: String
    var height: CGFloat = 44
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                Text(title).font(F.ui(14.5, .bold))
            }
            .padding(.leading, 11).padding(.trailing, 14)
            .frame(height: height)
            .foregroundStyle(T.onAccent)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.accent))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .hoverEffect(.lift)
    }
}

struct SecondaryButtonLabel: View {
    var symbol: String?
    var title: String
    var trailingSymbol: String? = nil
    var height: CGFloat = 44
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 16, weight: .medium)) }
            Text(title).font(F.ui(14.5, .bold))
            if let trailingSymbol { Image(systemName: trailingSymbol).font(.system(size: 16, weight: .medium)) }
        }
        .padding(.horizontal, 13)
        .frame(height: height)
        .foregroundStyle(T.ink)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(T.line2, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

/// Pill chip: active = accent tint, inactive = surface.
struct Chip: View {
    var label: String
    var active: Bool
    var dot: Color? = nil
    var height: CGFloat = 42
    var mono = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(label).font(mono ? F.mono(12, .semibold) : F.ui(14, .semibold)).lineLimit(1)
            }
            .padding(.leading, dot == nil ? 12 : 11).padding(.trailing, dot == nil ? 12 : 13)
            .frame(minWidth: 48, minHeight: height, maxHeight: height)
            .foregroundStyle(active ? T.accentInk : T.ink2)
            .background(Capsule().fill(active ? T.accentTint : T.surface))
            .overlay(Capsule().strokeBorder(active ? T.accent : T.line2, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .hoverEffect(.highlight)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Wrapping row layout (CSS flex-wrap).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var rowSpacing: CGFloat? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.init(width: maxW, height: nil))
            let w = min(s.width, maxW)
            if x > 0 && x + w > maxW { y += rowH + (rowSpacing ?? spacing); x = 0; rowH = 0 }
            x += w + spacing; rowH = max(rowH, s.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxW = bounds.width
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        var rows: [[(LayoutSubview, CGSize, CGFloat)]] = [[]]
        for v in subviews {
            let s = v.sizeThatFits(.init(width: maxW, height: nil))
            let w = min(s.width, maxW)
            if x > 0 && x + w > maxW { y += rowH + (rowSpacing ?? spacing); x = 0; rowH = 0; rows.append([]) }
            rows[rows.count - 1].append((v, CGSize(width: w, height: s.height), x))
            x += w + spacing; rowH = max(rowH, s.height)
        }
        y = 0
        for row in rows {
            let h = row.map(\.1.height).max() ?? 0
            for (v, s, rx) in row {
                v.place(at: CGPoint(x: bounds.minX + rx, y: bounds.minY + y + (h - s.height) / 2), proposal: .init(width: s.width, height: s.height))
            }
            y += h + (rowSpacing ?? spacing)
        }
    }
}
