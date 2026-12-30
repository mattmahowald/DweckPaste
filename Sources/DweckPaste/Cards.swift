import AppKit
import PasteCore
import SwiftUI
import UniformTypeIdentifiers

/// An app's name, icon and a color taken from the icon, dark enough for white text.
struct Source {
    let name: String, icon: NSImage?, tint: Color
    private static var known: [String: Source] = [:]
    static func of(_ id: String?) -> Source {
        guard let id else { return Source(name: "", icon: nil, tint: Color(red: 0.36, green: 0.40, blue: 0.46)) }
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
        case .image: return "Picture"
        case .files: return files.count == 1 ? (files[0].hasDirectoryPath ? "Folder" : "File") : "\(files.count) files"
        case .text: return color != nil ? "Color" : link != nil ? "Link" : isSVG ? "SVG" : "Text"
        }
    }
    /// Text that looks like the source of an SVG drawing, going by how it starts.
    var isSVG: Bool {
        guard kind == .text, !secret, length < 2_000_000 else { return false }
        let t = text.drop(while: \.isWhitespace).prefix(1_000).lowercased()
        return t.hasPrefix("<svg") || (t.hasPrefix("<?xml") || t.hasPrefix("<!doctype svg")) && t.contains("<svg")
    }
    var symbol: String {
        if secret { return "key.fill" }
        switch kind {
        case .image: return "photo"
        case .files: return "doc"
        case .text: return color != nil ? "paintpalette" : link != nil ? "link" : "text.alignleft"
        }
    }
    var detail: String {
        if secret { return "" }
        switch kind {
        case .image: return text.replacingOccurrences(of: "Picture ", with: "")
        case .files: return files.first?.deletingLastPathComponent().lastPathComponent ?? ""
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
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Type to search", text: $model.query).textFieldStyle(.plain).focused($focused)
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear search")
                    }
                }
                .font(.system(size: 14)).padding(.horizontal, 12).frame(width: 300, height: 32)
                .background(Capsule().fill(.primary.opacity(0.07)))
                Button { act(Clip(text: ""), .newSnippet) } label: { Image(systemName: "plus").font(.system(size: 13, weight: .medium)).frame(width: 32, height: 32).background(Circle().fill(.primary.opacity(0.07))) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("New snippet (⌘N)").accessibilityLabel("New snippet")
                Spacer()
                let paste = Prefs.d.bool(forKey: Key.panelPastes) ? "Paste" : "Copy"
                if model.marked.isEmpty {
                    HStack(spacing: 14) { hint("↩", paste); hint("⇧↩", "Plain text"); hint("Space", "Preview"); hint("⌥P", "Pin"); hint("⌘E", "Edit"); hint("⌘S", "Snippet"); hint("⌥S", "Select several") }
                } else {
                    HStack(spacing: 14) { hint("↩", "\(paste) \(model.marked.count) together"); hint("⌘↩", "Paste one at a time"); hint("⌥S", "Select"); hint("Esc", "Clear") }
                }
            }
            .padding(.horizontal, 20)
            if model.clips.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: model.query.isEmpty ? "list.bullet.clipboard" : "magnifyingglass").font(.title).foregroundStyle(.tertiary)
                    Text(model.query.isEmpty ? "Copy something and it will show up here." : "Nothing matches “\(model.query)”.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { cards }
        }
        .padding(.vertical, 16)
        .onAppear { focused = true }
    }

    private func hint(_ k: String, _ t: String) -> some View {
        HStack(spacing: 5) {
            Text(k).font(.system(size: 11, weight: .medium, design: .rounded)).padding(.horizontal, 5).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.08)))
            Text(t).font(.system(size: 12))
        }
        .foregroundStyle(.secondary)
    }

    private var cards: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(Array(model.clips.enumerated()), id: \.element.id) { i, c in
                        CardView(clip: c, number: i < 9 ? i + 1 : nil, selected: i == model.selected, history: model.history, mark: model.marked.firstIndex(of: c.id).map { $0 + 1 })
                            // Once cards are being picked, a click picks another instead of pasting.
                            .onTapGesture { act(c, model.marked.isEmpty && !NSEvent.modifierFlags.contains(.command) ? .use(.normal) : .mark) }
                            .contextMenu {
                                Button("Paste") { act(c, .use(.normal)) }
                                if c.kind != .image { Button("Paste as Plain Text") { act(c, .use(.plain)) } }
                                else if c.hasWords { Button("Paste Its Text") { act(c, .use(.plain)) } }
                                Button("Copy") { act(c, .use(.copy)) }
                                if c.editable { Button("Edit…") { act(c, .edit) } }
                                if c.kind == .text, !c.secret { Button(model.marked.contains(c.id) ? "Deselect" : "Select to Paste Together") { act(c, .mark) } }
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
                .padding(.horizontal, 20).padding(.vertical, 4)
            }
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
    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        let from = Source.of(clip.app)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let mark {
                    Text("\(mark)").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(from.tint)
                        .frame(width: 24, height: 24).background(Circle().fill(.white)).accessibilityLabel("Selected, number \(mark)")
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(clip.name ?? clip.kindName).font(.system(size: 13, weight: .semibold))
                        if clip.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).accessibilityLabel("Pinned") }
                    }
                    if clip.date != nil { Text(clip.ago).font(.system(size: 11)).opacity(0.9) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if let i = from.icon { Image(nsImage: i).resizable().frame(width: 32, height: 32).accessibilityLabel("from \(from.name)") }
                else { Image(systemName: clip.symbol).font(.system(size: 15, weight: .medium)).opacity(0.8).accessibilityHidden(true) }
            }
            .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 46).background(from.tint)
            content.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            HStack {
                Text(clip.detail).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if clip.hasWords { Image(systemName: "text.viewfinder").help("Has text you can search for. ⇧Return pastes the text.").accessibilityLabel("Has text") }
                if let number { Text("⌘\(number)").accessibilityHidden(true) }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 12).frame(height: 26)
        }
        .frame(width: 214, height: 212)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(shape)
        .overlay(shape.strokeBorder(selected || mark != nil ? Color.accentColor : Color.primary.opacity(0.10), lineWidth: selected ? 4 : mark != nil ? 2 : 1))
        .contentShape(shape)
        .help(from.name.isEmpty ? "" : "Copied from \(from.name)")
    }

    @ViewBuilder private var content: some View {
        if clip.secret {
            VStack(spacing: 8) {
                Image(systemName: "key.fill").font(.system(size: 30)).foregroundStyle(.secondary)
                Text("Disappears after one paste").font(.system(size: 12.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(12)
        } else if clip.kind == .image {
            if let i = Thumbs.picture(clip, history) { Fitted(image: i).padding(8) }
            else { Image(systemName: "photo").font(.system(size: 30)).foregroundStyle(.secondary).accessibilityHidden(true) }
        } else if clip.kind == .files {
            // The first file stands for them all. The title and the line under it say how many there are.
            VStack(spacing: 7) {
                if let f = clip.files.first { FileThumb(file: f).frame(maxHeight: FileThumbs.card.height) }
                Text(clip.firstLine(40)).font(.system(size: 12.5)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
        } else if let c = clip.color {
            Text(clip.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 17, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 10).padding(.vertical, 5).background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: c[0], green: c[1], blue: c[2], opacity: c[3]))
        } else if let u = clip.link, let title = clip.page, !title.isEmpty {
            let picture = Thumbs.picture(clip, history)
            VStack(alignment: .leading, spacing: 0) {
                if let picture { Color.clear.frame(height: 78).overlay { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill) }.clipped().accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(picture == nil ? 4 : 2)
                    Text((u.host ?? "").replacingOccurrences(of: "www.", with: "")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 12).padding(.top, 9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if let u = clip.link, let picture = Thumbs.picture(clip, history) {
            // A link straight to a picture, or to a page that offers a picture and no title.
            VStack(spacing: 0) {
                Fitted(image: picture).padding([.horizontal, .top], 8).accessibilityHidden(true)
                Text((u.host ?? "").replacingOccurrences(of: "www.", with: "")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 6)
            }
        } else if let u = clip.link {
            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: "link").font(.system(size: 18, weight: .medium)).foregroundStyle(.tint)
                Text((u.host ?? "").replacingOccurrences(of: "www.", with: "")).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(clip.text).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(12)
        } else if let drawing = Thumbs.drawing(clip, history) {
            Fitted(image: drawing).padding(8)
        } else {
            Text(clip.text.trimmingCharacters(in: .newlines)).font(.system(size: 12.5)).lineSpacing(1.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.horizontal, 12).padding(.top, 10)
        }
    }
}

struct PreviewView: View {
    let clip: Clip, image: NSImage?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(clip.name ?? clip.kindName).font(.headline).lineLimit(1)
                Spacer()
                Text([Source.of(clip.app).name, clip.ago, clip.detail].filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1)
            }
            if clip.secret { Text("Hidden. It disappears after one paste.").foregroundStyle(.secondary) }
            else if clip.link != nil {
                if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity) }
                if let t = clip.page, !t.isEmpty { Text(t).font(.title3.bold()).lineLimit(2) }
                Text(clip.text).foregroundStyle(.secondary).lineLimit(3)
            } else if clip.kind == .files {
                // Quick Look's drawing of the first file, no larger than it was made, or its icon when there is none.
                if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).shadow(color: .black.opacity(0.22), radius: 2, y: 0.5)
                    .frame(maxWidth: image.size.width, maxHeight: image.size.height).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else if let f = clip.files.first { Image(nsImage: Clip.icon(f)).resizable().frame(width: 64, height: 64).frame(maxWidth: .infinity, maxHeight: .infinity) }
                Text(clip.text).foregroundStyle(.secondary).lineLimit(4).truncationMode(.middle)
            } else if clip.kind == .text, let image {
                // The source of an SVG: what it draws, then how it starts.
                Fitted(image: image, least: 240, scrolls: true)
                Text(clip.text.prefix(600)).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).lineLimit(3)
            } else if let image { Fitted(image: image, least: 240, scrolls: true) }
            else {
                ScrollView {
                    Text(clip.text.prefix(20_000)).font(.system(size: 13)).lineSpacing(2).textSelection(.disabled).frame(maxWidth: .infinity, alignment: .leading)
                    if clip.length > 20_000 { Text("Showing the first 20,000 characters.").foregroundStyle(.secondary).padding(.top, 8) }
                }
            }
        }
        .padding(16)
    }
}
