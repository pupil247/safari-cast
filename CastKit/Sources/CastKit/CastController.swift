#if canImport(Network)
import Foundation
import Network

/// High-level, stateless operations. Each call opens its own connection and
/// closes it when done: playback continues on the Chromecast afterwards, and
/// play/pause/stop reattach to whatever app is running.
public enum CastController {
    public struct MediaRequest {
        public var url: String
        public var contentType: String?
        public var title: String?
        public var posterURL: String?

        public init(url: String, contentType: String? = nil, title: String? = nil, posterURL: String? = nil) {
            self.url = url
            self.contentType = contentType
            self.title = title
            self.posterURL = posterURL
        }
    }

    // MARK: Cast

    public static func castMedia(deviceId: String, _ media: MediaRequest) async throws -> [String: Any] {
        if case let .notCastable(reason) = MediaURL.castability(of: media.url) {
            throw CastError.notCastable(reason)
        }
        let channel = CastChannel(endpoint: CastDiscovery.endpoint(forDeviceId: deviceId))
        defer { channel.close() }
        try await channel.open()

        let app = try await launch(appId: CastProtocol.AppID.defaultMediaReceiver, on: channel)
        channel.connect(to: app.transportId)

        let contentType = media.contentType?.isEmpty == false ? media.contentType! : MediaURL.guessContentType(for: media.url)
        let rid = channel.makeRequestId()
        let reply = try await channel.request(
            namespace: CastProtocol.Namespace.media, to: app.transportId,
            payload: CastProtocol.load(url: media.url, contentType: contentType, title: media.title,
                                       posterURL: media.posterURL, requestId: rid),
            timeout: 30, what: "chargement de la vidéo")
        let type = reply["type"] as? String ?? "?"
        guard type == "MEDIA_STATUS" else {
            var detail = type
            if let reason = reply["reason"] as? String { detail += " (\(reason))" }
            if let code = reply["detailedErrorCode"] { detail += " code \(code)" }
            throw CastError.loadFailed(detail)
        }
        var out = summary(app: app, media: CastProtocol.mediaStatuses(fromMediaStatus: reply).first)
        out["contentType"] = contentType
        return out
    }

    public static func castYouTube(deviceId: String, videoId: String) async throws -> [String: Any] {
        guard MediaURL.isValidYouTubeID(videoId) else { throw CastError.badRequest("identifiant YouTube invalide") }
        let channel = CastChannel(endpoint: CastDiscovery.endpoint(forDeviceId: deviceId))
        defer { channel.close() }
        try await channel.open()

        let app = try await launch(appId: CastProtocol.AppID.youTube, on: channel)
        channel.connect(to: app.transportId)
        let mdx = try await channel.request(
            namespace: CastProtocol.Namespace.youTubeMDX, to: app.transportId,
            payload: CastProtocol.getMdxSessionStatus(), timeout: 15,
            what: "session YouTube") { message, json in
                message.namespace == CastProtocol.Namespace.youTubeMDX && YouTubeLounge.screenId(fromMdxStatus: json) != nil
            }
        guard let screenId = YouTubeLounge.screenId(fromMdxStatus: mdx) else {
            throw CastError.youTube("screenId introuvable")
        }
        try await YouTubeLoungeClient(screenId: screenId).play(videoId: videoId)
        var out = summary(app: app, media: nil)
        out["youtube"] = videoId
        return out
    }

    // MARK: Control

    public enum Command: String {
        case play = "PLAY"
        case pause = "PAUSE"
        case stop = "STOP"
    }

    public static func control(deviceId: String, _ command: Command) async throws -> [String: Any] {
        let channel = CastChannel(endpoint: CastDiscovery.endpoint(forDeviceId: deviceId))
        defer { channel.close() }
        try await channel.open()
        let app = try await currentMediaApp(on: channel)

        if command == .stop {
            // Quit the receiver app entirely (works for Default Media Receiver and YouTube).
            let rid = channel.makeRequestId()
            _ = try await channel.request(namespace: CastProtocol.Namespace.receiver, to: CastProtocol.receiverId,
                                          payload: CastProtocol.stopApp(sessionId: app.sessionId, requestId: rid),
                                          timeout: 10, what: "arrêt")
            return ["stopped": true, "app": app.displayName]
        }

        channel.connect(to: app.transportId)
        guard let media = try await mediaStatus(of: app, on: channel) else { throw CastError.noMediaSession }
        let rid = channel.makeRequestId()
        let reply = try await channel.request(
            namespace: CastProtocol.Namespace.media, to: app.transportId,
            payload: CastProtocol.mediaCommand(command.rawValue, mediaSessionId: media.mediaSessionId, requestId: rid),
            timeout: 10, what: command.rawValue.lowercased())
        return summary(app: app, media: CastProtocol.mediaStatuses(fromMediaStatus: reply).first ?? media)
    }

    public static func status(deviceId: String) async throws -> [String: Any] {
        let channel = CastChannel(endpoint: CastDiscovery.endpoint(forDeviceId: deviceId))
        defer { channel.close() }
        try await channel.open()
        let app: CastProtocol.RunningApp
        do {
            app = try await currentMediaApp(on: channel)
        } catch CastError.noRunningApp {
            return ["idle": true]
        }
        channel.connect(to: app.transportId)
        let media = try? await mediaStatus(of: app, on: channel)
        return summary(app: app, media: media)
    }

    // MARK: Helpers

    static func launch(appId: String, on channel: CastChannel) async throws -> CastProtocol.RunningApp {
        let rid = channel.makeRequestId()
        let reply = try await channel.request(
            namespace: CastProtocol.Namespace.receiver, to: CastProtocol.receiverId,
            payload: CastProtocol.launch(appId: appId, requestId: rid), timeout: 25,
            what: "lancement du lecteur") { message, json in
                guard message.namespace == CastProtocol.Namespace.receiver else { return false }
                let type = json["type"] as? String
                if type == "RECEIVER_STATUS" {
                    return CastProtocol.runningApps(fromReceiverStatus: json).contains { $0.appId == appId }
                }
                return CastProtocol.requestId(of: json) == rid
            }
        guard let app = CastProtocol.runningApps(fromReceiverStatus: reply).first(where: { $0.appId == appId }) else {
            let type = reply["type"] as? String ?? "?"
            let reason = reply["reason"] as? String
            throw CastError.launchFailed(reason.map { "\(type) (\($0))" } ?? type)
        }
        return app
    }

    static func currentMediaApp(on channel: CastChannel) async throws -> CastProtocol.RunningApp {
        let rid = channel.makeRequestId()
        let reply = try await channel.request(namespace: CastProtocol.Namespace.receiver, to: CastProtocol.receiverId,
                                              payload: CastProtocol.getReceiverStatus(requestId: rid),
                                              timeout: 10, what: "état du Chromecast")
        let apps = CastProtocol.runningApps(fromReceiverStatus: reply).filter { !$0.isIdleScreen }
        guard let app = apps.first(where: { $0.supportsMedia }) ?? apps.first else { throw CastError.noRunningApp }
        return app
    }

    static func mediaStatus(of app: CastProtocol.RunningApp, on channel: CastChannel) async throws -> CastProtocol.MediaStatus? {
        let rid = channel.makeRequestId()
        let reply = try await channel.request(namespace: CastProtocol.Namespace.media, to: app.transportId,
                                              payload: CastProtocol.getMediaStatus(requestId: rid),
                                              timeout: 10, what: "état de la lecture")
        return CastProtocol.mediaStatuses(fromMediaStatus: reply).first
    }

    static func summary(app: CastProtocol.RunningApp, media: CastProtocol.MediaStatus?) -> [String: Any] {
        var out: [String: Any] = ["app": app.displayName, "appId": app.appId]
        if let media {
            out["playerState"] = media.playerState
            if let t = media.currentTime { out["currentTime"] = t }
            if let d = media.duration { out["duration"] = d }
            if let title = media.title { out["title"] = title }
        }
        return out
    }
}

/// Queues a video on the YouTube receiver through the lounge API. Best effort:
/// this API is undocumented and may change without notice.
public struct YouTubeLoungeClient {
    public let screenId: String
    private let session: URLSession

    public init(screenId: String, session: URLSession = .shared) {
        self.screenId = screenId
        self.session = session
    }

    public func play(videoId: String) async throws {
        let token = try await loungeToken()
        let (sid, gsessionId) = try await bind(token: token)
        var comps = URLComponents(url: YouTubeLounge.bindURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "SID", value: sid),
            URLQueryItem(name: "gsessionid", value: gsessionId),
            URLQueryItem(name: "RID", value: "1"),
            URLQueryItem(name: "VER", value: "8"),
            URLQueryItem(name: "CVER", value: "1"),
        ]
        _ = try await post(comps.url!, body: YouTubeLounge.formBody(YouTubeLounge.setPlaylistBody(videoId: videoId)),
                           token: token, what: "setPlaylist")
    }

    private func loungeToken() async throws -> String {
        let data = try await post(YouTubeLounge.tokenURL,
                                  body: YouTubeLounge.formBody([("screen_ids", screenId)]),
                                  token: nil, what: "lounge token")
        guard let token = YouTubeLounge.loungeToken(fromTokenResponse: data) else {
            throw CastError.youTube("réponse inattendue (lounge token)")
        }
        return token
    }

    private func bind(token: String) async throws -> (String, String) {
        var comps = URLComponents(url: YouTubeLounge.bindURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "RID", value: "0"),
                            URLQueryItem(name: "VER", value: "8"),
                            URLQueryItem(name: "CVER", value: "1")]
        let deviceId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let data = try await post(comps.url!, body: YouTubeLounge.formBody(YouTubeLounge.bindInitBody(deviceId: deviceId)),
                                  token: token, what: "bind")
        guard let body = String(data: data, encoding: .utf8),
              let s = YouTubeLounge.session(fromBindResponse: body) else {
            throw CastError.youTube("réponse inattendue (bind)")
        }
        return (s.sid, s.gsessionId)
    }

    private func post(_ url: URL, body: String, token: String?, what: String) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        if let token { req.setValue(token, forHTTPHeaderField: YouTubeLounge.loungeHeader) }
        req.httpBody = Data(body.utf8)
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CastError.youTube("\(what) : HTTP \(status)") }
        return data
    }
}
#endif
