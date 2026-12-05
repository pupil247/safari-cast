import Foundation

/// Pure helpers for the (undocumented) YouTube "lounge" API used to queue a
/// video on the YouTube Cast receiver. The network side lives in
/// `YouTubeLoungeClient` (Apple platforms only).
public enum YouTubeLounge {
    public static let tokenURL = URL(string: "https://www.youtube.com/api/lounge/pairing/get_lounge_token_batch")!
    public static let bindURL = URL(string: "https://www.youtube.com/api/lounge/bc/bind")!
    public static let loungeHeader = "X-YouTube-LoungeId-Token"

    /// Extracts the screenId from an `mdxSessionStatus` message.
    public static func screenId(fromMdxStatus payload: [String: Any]) -> String? {
        guard payload["type"] as? String == "mdxSessionStatus",
              let data = payload["data"] as? [String: Any] else { return nil }
        return data["screenId"] as? String
    }

    /// Extracts the lounge token from the get_lounge_token_batch JSON response.
    public static func loungeToken(fromTokenResponse data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let screens = obj["screens"] as? [[String: Any]],
              let token = screens.first?["loungeToken"] as? String else { return nil }
        return token
    }

    /// Extracts (SID, gsessionid) from the first bind response, whose body
    /// looks like `[[0,["c","<SID>","",8]],[1,["S","<gsessionid>"]],...`.
    public static func session(fromBindResponse body: String) -> (sid: String, gsessionId: String)? {
        guard let sid = firstCapture(in: body, pattern: #"\["c","([^"]+)""#),
              let gs = firstCapture(in: body, pattern: #"\["S","([^"]+)"\]"#) else { return nil }
        return (sid, gs)
    }

    /// application/x-www-form-urlencoded body.
    public static func formBody(_ pairs: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return pairs.map { k, v in
            "\(k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)"
        }.joined(separator: "&")
    }

    public static func bindInitBody(deviceId: String) -> [(String, String)] {
        [("device", "REMOTE_CONTROL"), ("id", deviceId), ("name", "SafariCast"),
         ("mdx-version", "3"), ("pairing_type", "cast"), ("app", "android-phone-13.14.55")]
    }

    public static func setPlaylistBody(videoId: String, requestIndex: Int = 0) -> [(String, String)] {
        let p = "req\(requestIndex)_"
        return [("count", "1"),
                ("\(p)__sc", "setPlaylist"),
                ("\(p)_listId", ""),
                ("\(p)_currentTime", "0"),
                ("\(p)_currentIndex", "-1"),
                ("\(p)_audioOnly", "false"),
                ("\(p)_videoId", videoId)]
    }

    static func firstCapture(in s: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
}
