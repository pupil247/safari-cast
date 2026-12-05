import XCTest
@testable import CastKit

final class ProtocolTests: XCTestCase {
    func testLoadPayload() {
        let p = CastProtocol.load(url: "https://x/v.m3u8", contentType: "application/x-mpegURL",
                                  title: "Titre", posterURL: nil, requestId: 5)
        XCTAssertEqual(p["type"] as? String, "LOAD")
        XCTAssertEqual(p["requestId"] as? Int, 5)
        let media = p["media"] as? [String: Any]
        XCTAssertEqual(media?["contentId"] as? String, "https://x/v.m3u8")
        XCTAssertEqual(media?["streamType"] as? String, "BUFFERED")
        XCTAssertEqual((media?["metadata"] as? [String: Any])?["title"] as? String, "Titre")
        // Must be serializable.
        XCTAssertNotEqual(CastJSON.encode(p), "{}")
    }

    func testParseReceiverStatus() {
        let json = """
        {"requestId":3,"status":{"applications":[{"appId":"CC1AD845","displayName":"Default Media Receiver",
        "isIdleScreen":false,"namespaces":[{"name":"urn:x-cast:com.google.cast.media"}],
        "sessionId":"abc-123","statusText":"Ready","transportId":"web-5"}],
        "volume":{"level":1.0,"muted":false}},"type":"RECEIVER_STATUS"}
        """
        let payload = CastJSON.decode(json)!
        let apps = CastProtocol.runningApps(fromReceiverStatus: payload)
        XCTAssertEqual(apps.count, 1)
        XCTAssertEqual(apps[0].transportId, "web-5")
        XCTAssertEqual(apps[0].sessionId, "abc-123")
        XCTAssertTrue(apps[0].supportsMedia)
        XCTAssertEqual(CastProtocol.requestId(of: payload), 3)
    }

    func testParseMediaStatus() {
        let json = """
        {"type":"MEDIA_STATUS","requestId":9,"status":[{"mediaSessionId":1,"playerState":"PLAYING",
        "currentTime":12.5,"media":{"contentId":"https://x/v.mp4","duration":60,"metadata":{"title":"T"}}}]}
        """
        let s = CastProtocol.mediaStatuses(fromMediaStatus: CastJSON.decode(json)!)
        XCTAssertEqual(s.first?.mediaSessionId, 1)
        XCTAssertEqual(s.first?.playerState, "PLAYING")
        XCTAssertEqual(s.first?.currentTime, 12.5)
        XCTAssertEqual(s.first?.duration, 60)
        XCTAssertEqual(s.first?.title, "T")
    }

    func testYouTubeLoungeParsing() {
        XCTAssertEqual(YouTubeLounge.screenId(fromMdxStatus: ["type": "mdxSessionStatus", "data": ["screenId": "scr1"]]), "scr1")
        XCTAssertNil(YouTubeLounge.screenId(fromMdxStatus: ["type": "other"]))
        let token = #"{"screens":[{"screenId":"scr1","loungeToken":"tok","expiration":1}]}"#
        XCTAssertEqual(YouTubeLounge.loungeToken(fromTokenResponse: Data(token.utf8)), "tok")
        let bind = """
        148
        [[0,["c","SIDVALUE123","",8]
        ]
        ,[1,["S","GSESSION456"]]
        ,[2,["loungeStatus",{}]]]
        """
        let s = YouTubeLounge.session(fromBindResponse: bind)
        XCTAssertEqual(s?.sid, "SIDVALUE123")
        XCTAssertEqual(s?.gsessionId, "GSESSION456")
        XCTAssertNil(YouTubeLounge.session(fromBindResponse: "garbage"))
    }

    func testPlaylistFormBody() {
        let body = YouTubeLounge.formBody(YouTubeLounge.setPlaylistBody(videoId: "dQw4w9WgXcQ"))
        XCTAssertTrue(body.contains("req0___sc=setPlaylist"))
        XCTAssertTrue(body.contains("req0__videoId=dQw4w9WgXcQ"))
        XCTAssertTrue(body.hasPrefix("count=1&"))
        XCTAssertEqual(YouTubeLounge.formBody([("a b", "c&d=é")]), "a%20b=c%26d%3D%C3%A9")
    }

    func testRouterParse() throws {
        XCTAssertEqual(try NativeMessageRouter.parse(["action": "ping"]), .ping)
        XCTAssertEqual(try NativeMessageRouter.parse(["action": "discover", "timeout": 99]), .discover(timeout: 10))
        XCTAssertEqual(try NativeMessageRouter.parse(["action": "cast", "device": "cc", "youtubeId": "dQw4w9WgXcQ"]),
                       .castYouTube(device: "cc", videoId: "dQw4w9WgXcQ"))
        XCTAssertEqual(try NativeMessageRouter.parse(["action": "cast", "device": "cc", "url": "https://x/v.mp4", "title": "T"]),
                       .castMedia(device: "cc", url: "https://x/v.mp4", contentType: nil, title: "T", poster: nil))
        XCTAssertEqual(try NativeMessageRouter.parse(["action": "control", "device": "cc", "command": "PAUSE"]),
                       .control(device: "cc", command: "pause"))
        XCTAssertThrowsError(try NativeMessageRouter.parse(["action": "cast", "device": "cc", "url": "blob:https://x/1"])) { e in
            XCTAssertEqual((e as? CastError)?.code, "not_castable")
        }
        XCTAssertThrowsError(try NativeMessageRouter.parse(["action": "cast", "url": "https://x/v.mp4"]))
        XCTAssertThrowsError(try NativeMessageRouter.parse(["action": "nope"]))
        let reply = NativeMessageRouter.errorReply(CastError.noMediaSession)
        XCTAssertEqual(reply["ok"] as? Bool, false)
        XCTAssertEqual(reply["code"] as? String, "no_media_session")
    }
}
