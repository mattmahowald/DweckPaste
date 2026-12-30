import AppKit
import PasteCore
import SwiftUI
import UniformTypeIdentifiers

/// An app's name, icon and a color taken from the icon, dark enough for white text.
struct Source {
    let name: String, icon: NSImage?, tint: Color
    private static var known: [String: Source] = [:]
    static func of(_ id: String?) -> Source {
        guard let id else { return Source(name: "", icon: nil, tint: Theme.Colors.neutralHeader) }
        if let s = known[id] { return s }
        let icon = Rules.url(id).map { NSWorkspace.shared.icon(forFile: $0.path) }
        let s = Source(name: Rules.name(id), icon: icon, tint: icon.map(tint) ?? of(nil).tint)
        known[id] = s
        return s
    }
    private static func tint(_ i: NSImage) -> Color {
        let n = 24, r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        i.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        // Colorful pixels count most, so a white icon with a blue mark comes out blue.
        var sum = [0.0, 0, 0], total = 0.0
        for x in 0..<n { for y in 0..<n {
            guard let c = r.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.5 else { continue }
            let w = pow(c.saturationComponent, 2) * c.brightnessComponent + 0.005
            sum[0] += c.redComponent * w; sum[1] += c.greenComponent * w; sum[2] += c.blueComponent * w; total += w
        } }
        guard total > 0 else { return of(nil).tint }
        var v = sum.map { $0 / total }
        // White text needs a contrast of at least 4.5 to 1.
        func light(_ v: [Double]) -> Double { zip(v, [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + ($1.0 <= 0.04045 ? $1.0 / 12.92 : pow(($1.0 + 0.055) / 1.055, 2.4)) * $1.1 } }
        while light(v) > 0.18 { v = v.map { $0 * 0.95 } }
        return Color(red: v[0], green: v[1], blue: v[2])
    }
}

extension Clip {
    var kindName: String {
        if secret { return "Password" }
        switch kind {
        case .image: return pictures > 1 ? "\(pictures) pictures" : "Picture"
        case .files where isStack: return "\(files.count) picture files"
        case .files where photoFiles: return "Picture file"
        case .files: return files.count == 1 ? (files[0].hasDirectoryPath ? "Folder" : "File") : "\(files.count) files"
        case .text where inside > 0: return inside == 1 ? "Text with photo" : "Text with photos"
        case .text: return color != nil ? "Color" : link != nil ? "Link" : "Text"
        }
    }
    var symbol: String {
        if secret { return "key.fill" }
        if isStack { return "photo.stack" }
        switch kind {
        case .image: return "photo"
        case .files: return photoFiles ? "photo" : "doc"
        case .text where inside > 0: return "doc.richtext"
        case .text: return color != nil ? "paintpalette" : link != nil ? "link" : "text.alignleft"
        }
    }
    var detail: String {
        if secret { return "" }
        switch kind {
        case .image: return pictures > 1 ? "" : text.replacingOccurrences(of: "Picture ", with: "")
        case .files where photoFiles: return files[0].lastPathComponent
        case .files: return files.first?.deletingLastPathComponent().lastPathComponent ?? ""
        case .text where inside > 0: return inside == 1 ? "1 photo" : "\(inside) photos"
        case .text: return color != nil || link != nil ? "" : "\(length.formatted()) character\(length == 1 ? "" : "s")"
        }
    }
    /// A picture whose text has been read.
    var hasWords: Bool { kind == .image && words?.isEmpty == false }
    var ago: String {
        guard let date else { return "" }
        return -date.timeIntervalSinceNow < 60 ? "Just now" : date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }
    /// Chosen by file type alone, so nothing on disk is opened.
    static func icon(_ u: URL) -> NSImage { NSWorkspace.shared.icon(for: u.hasDirectoryPath ? .folder : UTType(filenameExtension: u.pathExtension) ?? .data) }
}

struct BarView: View {
    @ObservedObject var model: BarModel
    let act: (Clip, Bar.Action) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.md) {
                SearchWell(text: $model.query).frame(width: 300)
                WellButton(symbol: "plus", title: "New snippet", tip: "New snippet (⌘N)") { act(Clip(text: ""), .newSnippet) }
                Spacer(minLength: Theme.Space.lg)
                hints
            }
            .padding(.horizontal, Theme.Space.xl)
            if model.clips.isEmpty { empty } else { cards }
        }
        .padding(.top, Theme.Space.lg)
    }

    @ViewBuilder private var hints: some View {
        let paste = Prefs.d.bool(forKey: Key.panelPastes) ? "Paste" : "Copy"
        HStack(spacing: Theme.Space.md) {
            if model.marked.isEmpty {
                KeyHint("↩", paste); KeyHint("⇧↩", "Plain text"); KeyHint("Space", "Preview"); KeyHint("⌥P", "Pin"); if model.clip?.isStack == true { KeyHint("↑↓", "Flip photos") } else { KeyHint("⌘E", "Edit") }; KeyHint("⌘S", "Snippet"); KeyHint("⌥S", "Select several")
            } else {
                KeyHint("↩", "\(paste) \(model.marked.count) together"); KeyHint("⌘↩", "Paste one at a time"); KeyHint("⌥S", "Select"); KeyHint("Esc", "Clear")
            }
        }
        .lineLimit(1)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(model.query.isEmpty ? "Nothing copied yet" : "Nothing matches “\(model.query)”", systemImage: model.query.isEmpty ? "list.bullet.clipboard" : "magnifyingglass")
        } description: {
            Text(model.query.isEmpty ? "Copy something and it will show up here." : "Check the spelling, or try a different word.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cards: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Theme.Space.lg) {
                    ForEach(Array(model.clips.enumerated()), id: \.element.id) { i, c in
                        CardView(clip: c, number: i < 9 ? i + 1 : nil, selected: i == model.selected, history: model.history, mark: model.marked.firstIndex(of: c.id).map { $0 + 1 },
                                 page: model.page(c), flip: { act(c, .flip($0)) })
                            .onHover { over in if over { model.hovered = c.isStack ? c : nil } else if model.hovered?.id == c.id { model.hovered = nil } }
                            // Once cards are being picked, a click picks another instead of pasting.
                            .onTapGesture { act(c, model.marked.isEmpty && !NSEvent.modifierFlags.contains(.command) ? .use(.normal) : .mark) }
                            .contextMenu {
                                let picked = model.marked.contains(c.id)
                                let group = picked && model.marked.count > 1
                                Button(group ? "Paste \(model.marked.count) Together" : "Paste") { act(c, .use(.normal)) }
                                if group || c.kind != .image { Button("Paste as Plain Text") { act(c, .use(.plain)) } }
                                else if c.hasWords { Button("Paste Its Text") { act(c, .use(.plain)) } }
                                Button(group ? "Copy \(model.marked.count) Together" : "Copy") { act(c, .use(.copy)) }
                                if c.editable { Button("Edit…") { act(c, .edit) } }
                                if c.isStack { Button("Expand into \(c.photos) Cards") { act(c, .separate) } }
                                if !c.secret { Button(picked ? "Deselect" : "Select to Paste Together") { act(c, .mark) } }
                                Divider()
                                if !c.secret {
                                    Button("Preview") { act(c, .preview) }
                                    Button(c.pinned ? "Unpin" : "Pin") { act(c, .pin) }
                                    Button(c.name == nil ? "Save as Snippet…" : "Edit Snippet…") { act(c, .snippet) }
                                }
                                Divider()
                                Button("Delete") { act(c, .delete) }
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(i == model.selected ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { act(c, .use(.normal)) }
                            .onAppear {
                                if i == model.clips.count - 1 { act(c, .more) }
                                LinkPreviews.shared.load(c, into: model.history) { [weak model] in model?.arrived() }
                            }
                    }
                }
                .padding(.horizontal, Theme.Space.xl)
            }
            // The selected card's ring and shadow reach past the row.
            .scrollClipDisabled()
            .onAppear { go(scroll) }
            .onChange(of: model.selected) { go(scroll) }
            .onChange(of: model.query) { go(scroll) }
        }
    }
    private func go(_ s: ScrollViewProxy) { if let id = model.clip?.id { s.scrollTo(id, anchor: model.selected == 0 ? .trailing : nil) } }
}

struct CardView: View {
    let clip: Clip, number: Int?, selected: Bool, history: History
    var mark: Int?      // its place among the cards picked to paste together
    var page = 0        // the photo a stack is showing
    var flip: (Int) -> Void = { _ in }

    var body: some View {
        let from = Source.of(clip.app)
        VStack(spacing: 0) {
            header(from)
            content.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            footer
        }
        .frame(width: Theme.Size.card.width, height: Theme.Size.card.height)
        .cardChrome(selected: selected, picked: mark != nil)
        .help(from.name.isEmpty ? "" : "Copied from \(from.name)")
    }

    /// Colored by the app the copy came from, which is how a card is recognized at a glance.
    private func header(_ from: Source) -> some View {
        HStack(spacing: Theme.Space.sm) {
            if let mark { PickBadge(number: mark, tint: from.tint).transition(.scale.combined(with: .opacity)) }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: Theme.Space.xs) {
                    Text(clip.name ?? clip.kindName).font(Theme.Fonts.headline)
                    if clip.pinned { Image(systemName: "pin.fill").font(Theme.Fonts.micro).accessibilityLabel("Pinned") }
                }
                if clip.date != nil { Text(clip.ago).font(Theme.Fonts.caption).opacity(0.9) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let i = from.icon {
                Image(nsImage: i).resizable().frame(width: Theme.Size.appIcon, height: Theme.Size.appIcon)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1).accessibilityLabel("from \(from.name)")
            } else { Image(systemName: clip.symbol).font(Theme.Fonts.field.weight(.medium)).opacity(0.8).accessibilityHidden(true) }
        }
        .foregroundStyle(Theme.Colors.onAccent).padding(.horizontal, Theme.Space.md).frame(height: Theme.Size.cardHeader)
        .background(from.tint.gradient)
        .motion(Theme.Motion.appear, value: mark)
    }

    private var footer: some View {
        HStack {
            Text(clip.isStack ? "\(page + 1) of \(clip.photos)" : clip.detail).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: Theme.Space.xs)
            if clip.hasWords { Image(systemName: "text.viewfinder").help("Has text you can search for. ⇧Return pastes the text.").accessibilityLabel("Has text") }
            if let number { Text("⌘\(number)").accessibilityHidden(true) }
        }
        .font(Theme.Fonts.caption).monospacedDigit().foregroundStyle(.secondary).padding(.horizontal, Theme.Space.md).frame(height: Theme.Size.cardFooter)
    }

    @ViewBuilder private var content: some View {
        if clip.secret {
            VStack(spacing: Theme.Space.sm) {
                Image(systemName: "key.fill").font(Theme.Fonts.glyph).foregroundStyle(.tertiary)
                Text("One paste with DweckPaste").font(Theme.Fonts.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(Theme.Space.md)
        } else if clip.isStack {
            PhotoStack(clip: clip, page: page, history: history, selected: selected, flip: flip)
        } else if clip.kind == .image {
            if let i = history.thumb(clip.id).flatMap(NSImage.init(data:)) {
                Image(nsImage: i).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.key, style: .continuous)).padding(Theme.Space.sm)
            }
        } else if clip.photoFiles {
            PhotoFile(url: clip.files[0], size: 480) { i in
                Image(nsImage: i).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.key, style: .continuous)).padding(Theme.Space.sm)
            }
        } else if clip.inside > 0 {
            VStack(alignment: .leading, spacing: 0) {
                if let i = history.thumb(clip.id).flatMap(NSImage.init(data:)) {
                    Color.clear.frame(height: 78).overlay { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill) }.clipped().accessibilityHidden(true)
                }
                Text(clip.wording.trimmingCharacters(in: .whitespacesAndNewlines)).font(Theme.Fonts.callout).lineSpacing(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.horizontal, Theme.Space.md).padding(.top, Theme.Space.sm)
                    .fadesOut()
            }
        } else if clip.kind == .files {
            VStack(spacing: Theme.Space.sm) {
                if let f = clip.files.first { Image(nsImage: Clip.icon(f)).resizable().frame(width: 56, height: 56) }
                Text(clip.firstLine(40)).font(Theme.Fonts.callout).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
            }
            .padding(.horizontal, Theme.Space.md)
        } else if let c = clip.color {
            Text(clip.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(Theme.Fonts.swatch)
                .padding(.horizontal, Theme.Space.md).padding(.vertical, Theme.Space.xs)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.Colors.surface))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: c[0], green: c[1], blue: c[2], opacity: c[3]))
        } else if let u = clip.link, let title = clip.page, !title.isEmpty {
            let picture = history.thumb(clip.id).flatMap(NSImage.init(data:))
            VStack(alignment: .leading, spacing: 0) {
                if let picture { Color.clear.frame(height: 78).overlay { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill) }.clipped().accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(title).font(Theme.Fonts.headline).lineLimit(picture == nil ? 4 : 2)
                    Text((u.host ?? "").replacingOccurrences(of: "www.", with: "")).font(Theme.Fonts.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, Theme.Space.md).padding(.top, Theme.Space.sm)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if let u = clip.link {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Image(systemName: "link").font(Theme.Fonts.title).foregroundStyle(Theme.Colors.accent)
                Text((u.host ?? "").replacingOccurrences(of: "www.", with: "")).font(Theme.Fonts.headline).lineLimit(1)
                Text(clip.text).font(Theme.Fonts.callout).foregroundStyle(.secondary).lineLimit(3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(Theme.Space.md)
        } else {
            Text(clip.text.trimmingCharacters(in: .newlines)).font(Theme.Fonts.callout).lineSpacing(2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.horizontal, Theme.Space.md).padding(.top, Theme.Space.md)
                .fadesOut()
        }
    }
}

struct PreviewView: View {
    let clip: Clip, image: NSImage?
    var page = 0
    var body: some View {
        let from = Source.of(clip.app)
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            HStack(spacing: Theme.Space.sm) {
                if let i = from.icon { Image(nsImage: i).resizable().frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon).accessibilityHidden(true) }
                Text(clip.name ?? clip.kindName).font(Theme.Fonts.headline).lineLimit(1)
                Spacer()
                Text([from.name, clip.ago, clip.isStack ? "\(page + 1) of \(clip.photos)" : clip.detail].filter { !$0.isEmpty }.joined(separator: ", ")).font(Theme.Fonts.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            if clip.secret { Text("Hidden until pasted with DweckPaste or expired.").foregroundStyle(.secondary) }
            else if let rich = clip.rich { RichText(rtfd: rich) }
            else if clip.photoFiles, clip.files.indices.contains(page) {
                PhotoFile(url: clip.files[page], size: 1_400) { picture($0) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if clip.link != nil {
                if let image { picture(image) }
                if let t = clip.page, !t.isEmpty { Text(t).font(Theme.Fonts.title).lineLimit(2) }
                Text(clip.text).foregroundStyle(.secondary).lineLimit(3)
            } else if let image { picture(image) }
            else {
                ScrollView {
                    Text(clip.text.prefix(20_000)).font(Theme.Fonts.body).lineSpacing(2).textSelection(.disabled).frame(maxWidth: .infinity, alignment: .leading)
                    if clip.length > 20_000 { Text("Showing the first 20,000 characters.").foregroundStyle(.secondary).padding(.top, Theme.Space.sm) }
                }
            }
        }
        .padding(Theme.Space.lg)
    }
    private func picture(_ i: NSImage) -> some View {
        Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
