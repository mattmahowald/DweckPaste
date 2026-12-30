import Foundation

/// A version like 0.2.0: three numbers, as build.sh writes them. Tags put a "v" in front, so that is allowed.
public struct Version: Comparable, CustomStringConvertible {
    public let parts: [Int]

    public init?(_ s: String) {
        let p = (s.hasPrefix("v") ? s.dropFirst() : Substring(s)).split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 3, p.allSatisfy({ !$0.isEmpty && $0.count <= 9 && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        parts = p.map { Int($0)! }
    }

    /// By number, so 0.10.0 is newer than 0.9.0.
    public static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
    public var description: String { parts.map(String.init).joined(separator: ".") }
}

/// The newest release, as GitHub describes it.
public struct Update: Equatable {
    public let version: Version
    public let dmg: URL

    /// Reads GitHub's answer about a repository's latest release.
    /// Nil unless it is a finished release with the installer at its own https address under that repository.
    public static func read(_ json: Data, repo: String, asset: String = "DweckPaste.dmg") -> Update? {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              o["draft"] as? Bool != true, o["prerelease"] as? Bool != true,
              let tag = o["tag_name"] as? String, let v = Version(tag),
              let assets = o["assets"] as? [[String: Any]],
              let s = assets.first(where: { $0["name"] as? String == asset })?["browser_download_url"] as? String,
              let u = URL(string: s), u.scheme == "https", u.host == "github.com", u.port == nil, u.user == nil,
              u.path == "/\(repo)/releases/download/\(tag)/\(asset)" else { return nil }
        return Update(version: v, dmg: u)
    }

    /// GitHub hands a download on to its file servers. It may go nowhere else, and never off https.
    public static func mayFollow(_ u: URL) -> Bool {
        guard u.scheme == "https", let h = u.host?.lowercased() else { return false }
        return h == "github.com" || h.hasSuffix(".githubusercontent.com")
    }
}
