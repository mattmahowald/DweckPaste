import Foundation
import PasteCore

/// Reads the words in copied pictures so search can find them. One picture at a time, newest first, away from the main thread,
/// so a long history of pictures is worked through quietly. Nothing leaves this Mac.
final class PictureReader {
    private let history: History
    private let queue = DispatchQueue(label: "local.dweckpaste.picturetext", qos: .utility)
    private var busy = false
    // Successful writes leave the unread index. Only failures need to be skipped this run.
    private var failed = Set<Int64>()
    /// Runs on the main thread each time a picture's text has been saved.
    var done: (() -> Void)?
    /// A breath between pictures keeps a big backlog from keeping the Mac busy.
    static let pause = 0.3

    init(history: History) { self.history = history }

    /// Call on the main thread after a copy, at launch, and when the setting changes.
    func wake() {
        guard !busy, Prefs.d.bool(forKey: Key.pictureText) else { return }
        while let id = history.unread(failed.count + 1).first(where: { !failed.contains($0) }) {
            guard let pictures = history.clip(id: id)?.images, !pictures.isEmpty else { failed.insert(id); continue }
            read(pictures, id: id)
            return
        }
    }

    private func read(_ pictures: [Data], id: Int64) {
        busy = true
        queue.async { [weak self] in
            // A stack is found by the words in any of its pictures.
            let words = pictures.map { p in autoreleasepool { PictureText.read(p) } }.filter { !$0.isEmpty }.joined(separator: "\n")
            DispatchQueue.main.async {
                guard let self else { return }
                if self.history.setWords(id, words) { self.done?() }
                else { self.failed.insert(id) }
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause) { self.busy = false; self.wake() }
            }
        }
    }
}
