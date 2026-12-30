import AppKit
import SwiftUI

/// DweckPaste's design system, "Native teal": stock macOS in every way, with the logo's teal where the
/// system would use blue. The colors, type styles, spaces, corners and motions the app uses are named here.
/// A view that needs a color, font, gap or corner this file doesn't have should get a new token here.
///
/// The accent is not painted in code. `Assets.xcassets` defines it and `build.sh` puts it in the app, so macOS
/// itself draws toggles, focus rings, default buttons and selections in teal, and still honors an accent color
/// someone chose in System Settings, as Apple's own apps do.
enum Theme {
    enum Colors {
        /// What the system uses for selection and emphasis: teal, unless the person picked their own accent.
        static let accent = Color.accentColor
        /// Always the logo's teal, lighter on dark backgrounds so it stays readable. For the few brand moments
        /// (the welcome symbols) that shouldn't change with the system accent.
        static let brand = Color(nsColor: NSColor(named: "AccentColor") ?? NSColor(light: 0x1A5C6B, dark: 0x3A96A6))
        /// The fill behind a selected row. macOS derives it from the accent and keeps white text readable on it, light or dark.
        static let selection = Color(nsColor: .selectedContentBackgroundColor)
        /// Text and symbols on a selection or a card's header.
        static let onAccent = Color.white
        /// Cards and text wells: the color a document has.
        static let surface = Color(nsColor: .textBackgroundColor)
        /// Search fields and round buttons, which sit in the panel rather than on it.
        static let well = Color.primary.opacity(0.07)
        static let wellHover = Color.primary.opacity(0.12)
        static let keycap = Color.primary.opacity(0.08)
        /// The edge of a card at rest.
        static let hairline = Color.primary.opacity(0.10)
        /// The edge of a text well.
        static let border = Color(nsColor: .separatorColor)
        /// A card's header when the copy has no app to take a color from.
        static let neutralHeader = Color(red: 0.36, green: 0.40, blue: 0.46)
        static let success = Color.green
    }

    /// macOS's own text styles, so sizes match the rest of the Mac. The point sizes are the system's at its usual setting.
    enum Fonts {
        static let hero = Font.largeTitle.weight(.bold)                 // 26, the welcome title
        static let title = Font.title2.weight(.bold)                    // 17
        static let field = Font.title3                                  // 15, search fields
        static let headline = Font.headline                             // 13 bold
        static let body = Font.body                                     // 13
        static let callout = Font.callout                               // 12, text inside cards
        static let caption = Font.subheadline                           // 11, times, counts and hints
        static let micro = Font.footnote                                // 10, the smallest marks
        static let key = Font.system(.subheadline, design: .rounded).weight(.medium)
        static let badge = Font.system(.body, design: .rounded).weight(.bold)
        static let mono = Font.system(.title3, design: .monospaced)
        static let swatch = Font.system(.title2, design: .monospaced).weight(.semibold)
        /// Large symbols that stand in for content.
        static let glyph = Font.system(size: 30)
        static let feature = Font.system(size: 26)
    }

    /// A 4-point scale. Gaps between things come from here.
    enum Space {
        static let xxs: CGFloat = 2, xs: CGFloat = 4, sm: CGFloat = 8, md: CGFloat = 12, lg: CGFloat = 16, xl: CGFloat = 20, xxl: CGFloat = 28
    }

    /// Corners nest: a panel's is larger than a card's, which is larger than a control's.
    enum Radius {
        static let key: CGFloat = 5, control: CGFloat = 8, card: CGFloat = 14, list: CGFloat = 16, preview: CGFloat = 18, panel: CGFloat = 24
    }

    enum Size {
        /// Search fields, round buttons and list rows.
        static let control: CGFloat = 32
        static let card = CGSize(width: 214, height: 212)
        static let cardHeader: CGFloat = 46, cardFooter: CGFloat = 26
        static let appIcon: CGFloat = 32, rowIcon: CGFloat = 24
        /// How far the selection ring stands off a card, how thick it is, and how thick on a card that is picked but not selected.
        static let ringGap: CGFloat = 2, ring: CGFloat = 3, pickedRing: CGFloat = 2
    }

    enum Motion {
        /// Selection moving from one item to the next.
        static let select = Animation.snappy(duration: 0.22, extraBounce: 0.04)
        /// The pointer arriving and leaving.
        static let hover = Animation.easeOut(duration: 0.12)
        /// Something appearing or leaving, such as a badge.
        static let appear = Animation.spring(response: 0.3, dampingFraction: 0.72)
    }
}

extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    /// One color for light backgrounds and another for dark.
    convenience init(light: Int, dark: Int) {
        self.init(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light) }
    }
}

extension Color {
    init(hex: Int) { self.init(nsColor: NSColor(hex: hex)) }
}

extension View {
    /// Animates a change unless the person has asked macOS to reduce motion.
    func motion<V: Equatable>(_ a: Animation, value: V) -> some View { modifier(Moves(animation: a, value: value)) }
    /// A card: the surface, its corners and edge, and the ring and lift it gets when selected.
    func cardChrome(selected: Bool, picked: Bool) -> some View { modifier(CardChrome(selected: selected, picked: picked)) }
    /// Lets text that runs past the bottom of its space fade out, which says "there is more" without an ellipsis mid-list.
    func fadesOut() -> some View {
        mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }
    /// A well for editing text in.
    func textWell() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        return background(shape.fill(Theme.Colors.surface)).overlay(shape.strokeBorder(Theme.Colors.border))
    }
}

private struct Moves<V: Equatable>: ViewModifier {
    let animation: Animation, value: V
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.animation(still ? nil : animation, value: value) }
}

private struct CardChrome: ViewModifier {
    let selected: Bool, picked: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        let r = Theme.Radius.card, shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        // The ring stands off the card, as a focus ring does, so it never covers the content.
        let width = selected ? Theme.Size.ring : Theme.Size.pickedRing, off = Theme.Size.ringGap + width
        content
            .background(Theme.Colors.surface)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Colors.hairline))
            .overlay(RoundedRectangle(cornerRadius: r + off, style: .continuous)
                .strokeBorder(Theme.Colors.accent, lineWidth: width)
                .padding(-off).opacity(selected || picked ? 1 : 0))
            .contentShape(shape)
            .shadow(color: .black.opacity(selected ? 0.22 : hovering ? 0.14 : 0.07), radius: selected ? 12 : hovering ? 8 : 3, y: selected ? 5 : hovering ? 3 : 1)
            .scaleEffect(selected ? 1.02 : 1)
            .onHover { hovering = $0 }
            .motion(Theme.Motion.select, value: selected)
            .motion(Theme.Motion.select, value: picked)
            .motion(Theme.Motion.hover, value: hovering)
    }
}

/// A key as it is printed on a keyboard.
struct Keycap: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.key, style: .continuous)
        Text(key).font(Theme.Fonts.key).padding(.horizontal, 5).padding(.vertical, Theme.Space.xxs).frame(minWidth: 20)
            .background(shape.fill(Theme.Colors.keycap))
            .overlay(shape.strokeBorder(Theme.Colors.hairline))
    }
}

/// A key and what it does.
struct KeyHint: View {
    let key: String, does: String
    init(_ key: String, _ does: String) { self.key = key; self.does = does }
    var body: some View {
        HStack(spacing: 5) { Keycap(key); Text(does).font(Theme.Fonts.callout) }
            .foregroundStyle(.secondary).accessibilityElement(children: .combine)
    }
}

/// The search field of a panel. A capsule in the cards, where it stands alone; squared off in the list, where it sits above rows.
struct SearchWell: View {
    @Binding var text: String
    var capsule = true
    var clears = true

    var body: some View {
        HStack(spacing: Theme.Space.sm) {
            Image(systemName: "magnifyingglass").foregroundStyle(text.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.Colors.accent)).accessibilityHidden(true)
            TextField("Type to search", text: $text).textFieldStyle(.plain)
            if clears, !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search").transition(.scale.combined(with: .opacity))
            }
        }
        .font(Theme.Fonts.field).padding(.horizontal, Theme.Space.md).frame(height: Theme.Size.control)
        .background((capsule ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))).fill(Theme.Colors.well))
        .motion(Theme.Motion.hover, value: text.isEmpty)
    }
}

/// A round button that sits beside a search field.
struct WellButton: View {
    let symbol: String, title: String, tip: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(Theme.Fonts.body.weight(.medium)).frame(width: Theme.Size.control, height: Theme.Size.control)
                .background(Circle().fill(hovering ? Theme.Colors.wellHover : Theme.Colors.well)).contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundStyle(hovering ? .primary : .secondary).help(tip).accessibilityLabel(title)
        .onHover { hovering = $0 }.motion(Theme.Motion.hover, value: hovering)
    }
}

/// The count on a card picked to paste with others.
struct PickBadge: View {
    let number: Int, tint: Color
    var body: some View {
        Text("\(number)").font(Theme.Fonts.badge).foregroundStyle(tint).frame(width: 24, height: 24)
            .background(Circle().fill(.white)).accessibilityLabel("Selected, number \(number)")
    }
}

/// The floating panels' background: Liquid Glass where macOS has it, and the popover material before that.
enum Glass {
    static func panel(radius r: CGFloat) -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = r
            g.contentView = NSView()
            return g
        }
        #endif
        let v = NSVisualEffectView()
        v.material = .popover; v.state = .active; v.blendingMode = .behindWindow
        let m = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { NSBezierPath(roundedRect: $0, xRadius: r, yRadius: r).fill(); return true }
        m.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        v.maskImage = m
        return v
    }

    /// Where a panel's content goes: inside the glass where there is glass, else the panel's own view.
    static func holder(_ panel: NSView) -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let c = (panel as? NSGlassEffectView)?.contentView { return c }
        #endif
        return panel
    }

    /// Puts a panel's content on its glass, replacing what was there.
    static func fill(_ panel: NSView, with host: NSView) {
        let into = holder(panel)
        into.subviews.forEach { $0.removeFromSuperview() }
        host.frame = into.bounds; host.autoresizingMask = [.width, .height]
        into.addSubview(host)
    }
}
