import Foundation
import ImageIO
import Vision

/// Reads the words in a picture with macOS's own text recognition. Everything happens on this Mac.
public enum PictureText {
    /// Bigger pictures than this take too long and too much memory to be worth reading.
    static let mostPixels = 50_000_000
    static let mostCharacters = 20_000

    /// The text found, one line per line of the picture. Empty when there is none or the picture can't be read.
    /// Slow: call it away from the main thread.
    public static func read(_ image: Data, languages: [String] = Locale.preferredLanguages) -> String {
        // Read from the dots, upright, whatever form the picture is kept in: the first frame or page when there are several.
        guard let s = Pictures.size(image), s.width >= 8, s.height >= 8, s.width * s.height <= mostPixels, let dots = Pictures.image(image) else { return "" }
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.usesLanguageCorrection = true
        let known = usable(languages, among: (try? r.supportedRecognitionLanguages()) ?? [])
        if !known.isEmpty { r.recognitionLanguages = known }
        guard (try? VNImageRequestHandler(cgImage: dots).perform([r])) != nil else { return "" }
        let lines = (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return String(lines.joined(separator: "\n").prefix(mostCharacters))
    }

    /// The user's languages that Vision can read, in their order. "en-GB" settles for "en-US" when that is all there is.
    public static func usable(_ wanted: [String], among supported: [String]) -> [String] {
        func language(_ id: String) -> Substring { id.split(separator: "-").first ?? "" }
        var out: [String] = []
        for w in wanted {
            guard let m = supported.first(where: { $0 == w }) ?? supported.first(where: { language($0) == language(w) }), !out.contains(m) else { continue }
            out.append(m)
        }
        return out
    }
}
