import XCTest
@testable import CastKit

final class MediaURLTests: XCTestCase {
    func testYouTubeIDs() {
        let cases: [(String, String?)] = [
            ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", "dQw4w9WgXcQ"),
            ("https://youtube.com/watch?feature=share&v=dQw4w9WgXcQ&t=42s", "dQw4w9WgXcQ"),
            ("https://m.youtube.com/watch?v=dQw4w9WgXcQ", "dQw4w9WgXcQ"),
            ("https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RD", "dQw4w9WgXcQ"),
            ("https://youtu.be/dQw4w9WgXcQ?si=abc", "dQw4w9WgXcQ"),
            ("https://www.youtube.com/shorts/abcdefghijk", "abcdefghijk"),
            ("https://www.youtube.com/embed/A-b_c1234567", nil), // 12 chars
            ("https://www.youtube.com/embed/A-b_c123456", "A-b_c123456"),
            ("https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ", "dQw4w9WgXcQ"),
            ("https://www.youtube.com/live/dQw4w9WgXcQ", "dQw4w9WgXcQ"),
            ("https://www.youtube.com/", nil),
            ("https://www.youtube.com/watch?v=short", nil),
            ("https://notyoutube.com/watch?v=dQw4w9WgXcQ", nil),
            ("https://vimeo.com/12345", nil),
            ("not a url", nil),
        ]
        for (input, expected) in cases {
            XCTAssertEqual(MediaURL.youTubeVideoID(from: input), expected, input)
        }
    }

    func testCastability() {
        XCTAssertEqual(MediaURL.castability(of: "https://cdn.example.com/v.mp4"), .castable)
        XCTAssertEqual(MediaURL.castability(of: "http://192.168.1.5/v.m3u8"), .castable)
        if case .castable = MediaURL.castability(of: "blob:https://example.com/1234") { XCTFail("blob castable") }
        if case .castable = MediaURL.castability(of: "data:video/mp4;base64,AAAA") { XCTFail("data castable") }
        if case .castable = MediaURL.castability(of: "ftp://example.com/v.mp4") { XCTFail("ftp castable") }
    }

    func testContentTypeGuess() {
        XCTAssertEqual(MediaURL.guessContentType(for: "https://x/a/master.m3u8?token=1"), "application/x-mpegURL")
        XCTAssertEqual(MediaURL.guessContentType(for: "https://x/manifest.mpd"), "application/dash+xml")
        XCTAssertEqual(MediaURL.guessContentType(for: "https://x/video.MP4"), "video/mp4")
        XCTAssertEqual(MediaURL.guessContentType(for: "https://x/video.webm"), "video/webm")
        XCTAssertEqual(MediaURL.guessContentType(for: "https://x/song.mp3"), "audio/mpeg")
        XCTAssertEqual(MediaURL.guessContentType(for: "https://x/play?format=m3u8"), "application/x-mpegURL")
        XCTAssertEqual(MediaURL.guessContentType(for: "https://x/stream"), "video/mp4")
    }

    func testManualAddress() {
        XCTAssertEqual(CastDevice.manualAddress(fromId: "ip:192.168.1.20")?.host, "192.168.1.20")
        XCTAssertEqual(CastDevice.manualAddress(fromId: "ip:192.168.1.20")?.port, 8009)
        XCTAssertEqual(CastDevice.manualAddress(fromId: "ip:10.0.0.2:8010")?.port, 8010)
        XCTAssertEqual(CastDevice.manualAddress(fromId: "ip:[fe80::1]:8009")?.host, "fe80::1")
        XCTAssertNil(CastDevice.manualAddress(fromId: "Chromecast-abc"))
        XCTAssertNil(CastDevice.manualAddress(fromId: "ip:"))
    }
}
