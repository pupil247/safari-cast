import Foundation

/// Constants and payload builders for the Cast v2 JSON namespaces.
public enum CastProtocol {
    public static let defaultPort: UInt16 = 8009
    public static let serviceType = "_googlecast._tcp"
    public static let receiverId = "receiver-0"

    public enum Namespace {
        public static let connection = "urn:x-cast:com.google.cast.tp.connection"
        public static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
        public static let receiver = "urn:x-cast:com.google.cast.receiver"
        public static let media = "urn:x-cast:com.google.cast.media"
        public static let youTubeMDX = "urn:x-cast:com.google.youtube.mdx"
    }

    public enum AppID {
        public static let defaultMediaReceiver = "CC1AD845"
        public static let youTube = "233637DE"
    }

    // MARK: Payloads

    public static func connect() -> [String: Any] {
        ["type": "CONNECT", "origin": [String: Any]()]
    }
    public static func close() -> [String: Any] { ["type": "CLOSE"] }
    public static func ping() -> [String: Any] { ["type": "PING"] }
    public static func pong() -> [String: Any] { ["type": "PONG"] }

    public static func getReceiverStatus(requestId: Int) -> [String: Any] {
        ["type": "GET_STATUS", "requestId": requestId]
    }

    public static func launch(appId: String, requestId: Int) -> [String: Any] {
        ["type": "LAUNCH", "appId": appId, "requestId": requestId]
    }

    public static func stopApp(sessionId: String, requestId: Int) -> [String: Any] {
        ["type": "STOP", "sessionId": sessionId, "requestId": requestId]
    }

    public static func load(url: String, contentType: String, title: String?, posterURL: String?,
                            streamType: String = "BUFFERED", requestId: Int) -> [String: Any] {
        var metadata: [String: Any] = ["metadataType": 0]
        if let title, !title.isEmpty { metadata["title"] = title }
        if let posterURL, !posterURL.isEmpty { metadata["images"] = [["url": posterURL]] }
        return [
            "type": "LOAD",
            "requestId": requestId,
            "autoplay": true,
            "currentTime": 0,
            "media": [
                "contentId": url,
                "contentUrl": url,
                "contentType": contentType,
                "streamType": streamType,
                "metadata": metadata,
            ] as [String: Any],
        ]
    }

    public static func getMediaStatus(requestId: Int) -> [String: Any] {
        ["type": "GET_STATUS", "requestId": requestId]
    }

    /// PLAY / PAUSE / STOP on the media namespace.
    public static func mediaCommand(_ type: String, mediaSessionId: Int, requestId: Int) -> [String: Any] {
        ["type": type, "mediaSessionId": mediaSessionId, "requestId": requestId]
    }

    public static func getMdxSessionStatus() -> [String: Any] {
        ["type": "getMdxSessionStatus"]
    }

    // MARK: Status parsing

    public struct RunningApp: Equatable {
        public var appId: String
        public var displayName: String
        public var sessionId: String
        public var transportId: String
        public var namespaces: [String]
        public var isIdleScreen: Bool

        public var supportsMedia: Bool { namespaces.contains(Namespace.media) }
    }

    /// Parses a RECEIVER_STATUS payload into the list of running apps.
    public static func runningApps(fromReceiverStatus payload: [String: Any]) -> [RunningApp] {
        guard let status = payload["status"] as? [String: Any],
              let apps = status["applications"] as? [[String: Any]] else { return [] }
        return apps.compactMap { app in
            guard let appId = app["appId"] as? String,
                  let sessionId = app["sessionId"] as? String,
                  let transportId = app["transportId"] as? String else { return nil }
            let ns = (app["namespaces"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            return RunningApp(appId: appId,
                              displayName: app["displayName"] as? String ?? appId,
                              sessionId: sessionId,
                              transportId: transportId,
                              namespaces: ns,
                              isIdleScreen: app["isIdleScreen"] as? Bool ?? false)
        }
    }

    public struct MediaStatus: Equatable {
        public var mediaSessionId: Int
        public var playerState: String
        public var currentTime: Double?
        public var duration: Double?
        public var title: String?
        public var contentId: String?
    }

    public static func mediaStatuses(fromMediaStatus payload: [String: Any]) -> [MediaStatus] {
        guard let list = payload["status"] as? [[String: Any]] else { return [] }
        return list.compactMap { s in
            guard let id = (s["mediaSessionId"] as? NSNumber)?.intValue else { return nil }
            let media = s["media"] as? [String: Any]
            let metadata = media?["metadata"] as? [String: Any]
            return MediaStatus(mediaSessionId: id,
                               playerState: s["playerState"] as? String ?? "UNKNOWN",
                               currentTime: (s["currentTime"] as? NSNumber)?.doubleValue,
                               duration: (media?["duration"] as? NSNumber)?.doubleValue,
                               title: metadata?["title"] as? String,
                               contentId: media?["contentId"] as? String)
        }
    }

    /// Integer request id from a payload (JSON numbers decode as NSNumber).
    public static func requestId(of payload: [String: Any]) -> Int? {
        (payload["requestId"] as? NSNumber)?.intValue
    }
}
