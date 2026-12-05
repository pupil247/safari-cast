import Foundation

public enum MediaURL {
    /// Extracts an 11-character YouTube video id from youtube.com/watch,
    /// youtu.be, /shorts/, /embed/, /live/ and /v/ URLs (www., m., music.
    /// and youtube-nocookie.com hosts included). Returns nil otherwise.
    public static func youTubeVideoID(from string: String) -> String? {
        guard let comps = URLComponents(string: string.trimmingCharacters(in: .whitespaces)),
              let rawHost = comps.host?.lowercased() else { return nil }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        let parts = comps.path.split(separator: "/").map(String.init)
        var candidate: String?

        if host == "youtu.be" {
            candidate = parts.first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com" {
            if parts.first == "watch" {
                candidate = comps.queryItems?.first(where: { $0.name == "v" })?.value
            } else if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(parts[0]) {
                candidate = parts[1]
            }
        }
        guard let id = candidate, isValidYouTubeID(id) else { return nil }
        return id
    }

    public static func isValidYouTubeID(_ id: String) -> Bool {
        guard id.count == 11 else { return false }
        return id.unicodeScalars.allSatisfy { s in
            (s >= "A" && s <= "Z") || (s >= "a" && s <= "z") || (s >= "0" && s <= "9") || s == "-" || s == "_"
        }
    }

    /// Whether a URL can be handed to a Chromecast at all. `blob:`, `data:`
    /// and `mediastream:` URLs only exist inside the browser tab.
    public static func castability(of string: String) -> Castability {
        let lower = string.lowercased()
        if lower.hasPrefix("blob:") { return .notCastable(reason: "blob: URL (Media Source Extensions) only exists inside the browser tab") }
        if lower.hasPrefix("data:") { return .notCastable(reason: "data: URL is embedded in the page") }
        if lower.hasPrefix("mediastream:") { return .notCastable(reason: "live capture stream") }
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return .notCastable(reason: "not an http(s) URL")
        }
        return .castable
    }

    public enum Castability: Equatable {
        case castable
        case notCastable(reason: String)
    }

    /// Best-effort MIME type for the Default Media Receiver, from the URL path.
    public static func guessContentType(for string: String) -> String {
        let path = (URLComponents(string: string)?.path ?? string).lowercased()
        let ext = (path as NSString).pathExtension
        switch ext {
        case "m3u8", "m3u": return "application/x-mpegURL"
        case "mpd": return "application/dash+xml"
        case "ism", "isml": return "application/vnd.ms-sstr+xml"
        case "mp4", "m4v", "mov": return "video/mp4"
        case "webm": return "video/webm"
        case "mkv": return "video/x-matroska"
        case "mp3": return "audio/mpeg"
        case "m4a", "aac": return "audio/mp4"
        case "ogg", "oga": return "audio/ogg"
        case "opus": return "audio/ogg"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        default:
            // Some CDNs hide the extension in the query (e.g. ?format=m3u8).
            let lowerAll = string.lowercased()
            if lowerAll.contains("m3u8") { return "application/x-mpegURL" }
            if lowerAll.contains(".mpd") || lowerAll.contains("format=mpd") { return "application/dash+xml" }
            return "video/mp4"
        }
    }
}
