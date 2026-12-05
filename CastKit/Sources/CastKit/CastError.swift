import Foundation

public enum CastError: LocalizedError, Equatable {
    case connectionFailed(String)
    case timeout(String)
    case closed
    case discoveryFailed(String)
    case launchFailed(String)
    case loadFailed(String)
    case noRunningApp
    case noMediaSession
    case notCastable(String)
    case youTube(String)
    case badRequest(String)

    public var errorDescription: String? {
        switch self {
        case .connectionFailed(let s): return "Connexion au Chromecast impossible : \(s)"
        case .timeout(let s): return "Délai dépassé (\(s))"
        case .closed: return "Le Chromecast a fermé la connexion"
        case .discoveryFailed(let s): return "Recherche des Chromecast impossible : \(s)"
        case .launchFailed(let s): return "Le Chromecast n'a pas pu lancer le lecteur : \(s)"
        case .loadFailed(let s): return "Le Chromecast n'a pas pu lire cette vidéo : \(s)"
        case .noRunningApp: return "Rien n'est en cours de lecture sur ce Chromecast"
        case .noMediaSession: return "Aucune session média active sur ce Chromecast"
        case .notCastable(let s): return "Lien non diffusable : \(s)"
        case .youTube(let s): return "YouTube : \(s)"
        case .badRequest(let s): return "Requête invalide : \(s)"
        }
    }

    /// Short machine-readable code for the extension UI.
    public var code: String {
        switch self {
        case .connectionFailed: return "connection_failed"
        case .timeout: return "timeout"
        case .closed: return "closed"
        case .discoveryFailed: return "discovery_failed"
        case .launchFailed: return "launch_failed"
        case .loadFailed: return "load_failed"
        case .noRunningApp: return "no_running_app"
        case .noMediaSession: return "no_media_session"
        case .notCastable: return "not_castable"
        case .youTube: return "youtube"
        case .badRequest: return "bad_request"
        }
    }
}
