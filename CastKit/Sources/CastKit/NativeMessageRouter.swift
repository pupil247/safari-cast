import Foundation

/// Messages exchanged with the Safari extension (browser.runtime.sendNativeMessage).
///
/// Request:  `{ "action": "ping" | "discover" | "cast" | "control" | "status", ... }`
/// Reply:    `{ "ok": true, ... }` or `{ "ok": false, "error": "...", "code": "..." }`
public enum NativeMessageRouter {
    public static let version = "0.1.1"

    public enum Action: Equatable {
        case ping
        case discover(timeout: Double)
        case castMedia(device: String, url: String, contentType: String?, title: String?, poster: String?)
        case castYouTube(device: String, videoId: String)
        case control(device: String, command: String)
        case status(device: String)
    }

    /// Validates and decodes an incoming message (pure, unit-tested).
    public static func parse(_ message: [String: Any]) throws -> Action {
        guard let action = message["action"] as? String else { throw CastError.badRequest("action manquante") }
        func device() throws -> String {
            guard let d = message["device"] as? String, !d.isEmpty else { throw CastError.badRequest("aucun Chromecast choisi") }
            return d
        }
        switch action {
        case "ping":
            return .ping
        case "discover":
            let t = (message["timeout"] as? NSNumber)?.doubleValue ?? 3
            return .discover(timeout: min(max(t, 1), 10))
        case "cast":
            let d = try device()
            if let yt = message["youtubeId"] as? String, !yt.isEmpty {
                guard MediaURL.isValidYouTubeID(yt) else { throw CastError.badRequest("identifiant YouTube invalide") }
                return .castYouTube(device: d, videoId: yt)
            }
            guard let url = message["url"] as? String, !url.isEmpty else { throw CastError.badRequest("aucune URL") }
            if case let .notCastable(reason) = MediaURL.castability(of: url) { throw CastError.notCastable(reason) }
            return .castMedia(device: d, url: url,
                              contentType: message["contentType"] as? String,
                              title: message["title"] as? String,
                              poster: message["poster"] as? String)
        case "control":
            let d = try device()
            let cmd = (message["command"] as? String ?? "").lowercased()
            guard ["play", "pause", "stop"].contains(cmd) else { throw CastError.badRequest("commande inconnue") }
            return .control(device: d, command: cmd)
        case "status":
            return .status(device: try device())
        default:
            throw CastError.badRequest("action inconnue : \(action)")
        }
    }

    public static func errorReply(_ error: Error) -> [String: Any] {
        if let e = error as? CastError {
            return ["ok": false, "error": e.errorDescription ?? "\(e)", "code": e.code]
        }
        return ["ok": false, "error": error.localizedDescription, "code": "error"]
    }

    #if canImport(Network)
    public static func handle(_ message: [String: Any]) async -> [String: Any] {
        do {
            var reply: [String: Any]
            switch try parse(message) {
            case .ping:
                reply = ["version": version]
            case .discover(let timeout):
                reply = ["devices": try await CastDiscovery.discover(timeout: timeout).map(\.dictionary)]
            case let .castMedia(device, url, contentType, title, poster):
                reply = try await CastController.castMedia(
                    deviceId: device,
                    .init(url: url, contentType: contentType, title: title, posterURL: poster))
            case let .castYouTube(device, videoId):
                reply = try await CastController.castYouTube(deviceId: device, videoId: videoId)
            case let .control(device, command):
                let cmd = CastController.Command(rawValue: command.uppercased()) ?? .pause
                reply = try await CastController.control(deviceId: device, cmd)
            case let .status(device):
                reply = try await CastController.status(deviceId: device)
            }
            reply["ok"] = true
            return reply
        } catch {
            return errorReply(error)
        }
    }
    #endif
}
