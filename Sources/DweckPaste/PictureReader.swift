import Foundation
import PasteCore

/// Reads the words in copied pictures so search can find them. One picture at a time, newest first, away from the main thread,
/// so a long history of pictures is worked through quietly. Nothing leaves this Mac.
final class PictureReader {
    private let history: History
    private let queue = DispatchQueue(label: "local.dweckpaste.picturetext", qos: .utility)
    private var busy = false
    /// Pictures already handed over in this run, in case saving their result failed.
    private var tried = Set<Int64>()
    /// Runs on the main thread each time a picture's text has been saved.
    var done: (() -> Void)?
    /// A breath between pictures keeps a big backlog from keeping the Mac busy.
    static let pause = 0.3

    init(history: History) { self.history = history }

    /// Call on the main thread after a copy, at launch, and when the setting changes.
    func wake() {
        guard !busy, Prefs.d.bool(forKey: Key.pictureText) else { return }
        guard let id = history.unread(tried.count + 1).first(where: { !tried.contains($0) }) else { return }
        tried.insert(id)
        guard let picture = history.clip(id: id)?.image else { wake(); return }
        busy = true
        queue.async { [weak self] in
            let words = PictureText.read(picture)
            DispatchQueue.main.async {
                guard let self else { return }
                self.history.setWords(id, words)
                self.done?()
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause) { self.busy = false; self.wake() }
            }
        }
    }
}
