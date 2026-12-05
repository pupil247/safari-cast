// Run: node --test extension-tests/
const test = require("node:test");
const assert = require("node:assert/strict");
const D = require("../SafariCastExtension/Resources/detect.js");

test("youTubeVideoId handles watch, youtu.be, shorts, embed", () => {
  assert.equal(D.youTubeVideoId("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1"), "dQw4w9WgXcQ");
  assert.equal(D.youTubeVideoId("https://m.youtube.com/watch?v=dQw4w9WgXcQ"), "dQw4w9WgXcQ");
  assert.equal(D.youTubeVideoId("https://youtu.be/dQw4w9WgXcQ?si=x"), "dQw4w9WgXcQ");
  assert.equal(D.youTubeVideoId("https://www.youtube.com/shorts/abcdefghijk"), "abcdefghijk");
  assert.equal(D.youTubeVideoId("https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ"), "dQw4w9WgXcQ");
  assert.equal(D.youTubeVideoId("https://www.youtube.com/feed/subscriptions"), null);
  assert.equal(D.youTubeVideoId("https://evil-youtube.com/watch?v=dQw4w9WgXcQ"), null);
  assert.equal(D.youTubeVideoId("garbage"), null);
});

test("kindOf classifies URLs", () => {
  assert.equal(D.kindOf("https://x/master.m3u8?t=1"), "hls");
  assert.equal(D.kindOf("https://x/manifest.mpd"), "dash");
  assert.equal(D.kindOf("https://x/v.mp4#t=3"), "file");
  assert.equal(D.kindOf("https://x/a.mp3"), "audio");
  assert.equal(D.kindOf("https://x/page"), "unknown");
});

test("blob: video is skipped with a reason, HLS manifest from network is offered", () => {
  const r = D.analyze({
    pageUrl: "https://site.example/watch/1",
    title: "Film",
    videos: [{ src: "", currentSrc: "blob:https://site.example/abcd", paused: false, sources: [] }],
    resources: [
      "https://cdn.example/hls/720p/seg-001.ts",
      "https://cdn.example/hls/720p/index-v1.m3u8",
      "https://cdn.example/hls/master.m3u8?token=abc",
      "https://cdn.example/app.js",
    ],
    links: [],
    meta: [],
    frames: [],
  });
  assert.equal(r.skipped.length, 1);
  assert.match(r.skipped[0].reason, /blob:/);
  assert.equal(r.candidates[0].url, "https://cdn.example/hls/master.m3u8?token=abc");
  assert.equal(r.candidates[0].kind, "hls");
  assert.ok(!r.candidates.some((c) => c.url.endsWith(".ts")));
  assert.ok(!r.candidates.some((c) => c.url.endsWith(".js")));
});

test("playing <video> src wins and relative URLs are resolved", () => {
  const r = D.analyze({
    pageUrl: "https://site.example/dir/page.html",
    videos: [
      { src: "", currentSrc: "", paused: true, sources: [{ src: "media/clip.webm", type: "video/webm" }] },
      { src: "https://site.example/movie.mp4", currentSrc: "https://site.example/movie.mp4", paused: false, sources: [], poster: "https://site.example/p.jpg" },
    ],
    resources: [], links: ["https://site.example/download/other.mp4"], meta: [], frames: [],
  });
  assert.equal(r.candidates[0].url, "https://site.example/movie.mp4");
  assert.equal(r.candidates[0].source, "video-playing");
  assert.equal(r.candidates[0].poster, "https://site.example/p.jpg");
  assert.ok(r.candidates.some((c) => c.url === "https://site.example/dir/media/clip.webm"));
  assert.equal(r.candidates[r.candidates.length - 1].source, "link");
});

test("source type application/x-mpegURL is treated as HLS", () => {
  const r = D.analyze({
    pageUrl: "https://a.example/",
    videos: [{ src: "", currentSrc: "", paused: true, sources: [{ src: "/live/stream", type: "application/x-mpegURL" }] }],
  });
  assert.equal(r.candidates[0].kind, "hls");
  assert.equal(r.candidates[0].url, "https://a.example/live/stream");
});

test("YouTube detected from page URL and from embedded iframe", () => {
  assert.deepEqual(D.analyze({ pageUrl: "https://www.youtube.com/watch?v=dQw4w9WgXcQ" }).youtube, { id: "dQw4w9WgXcQ", from: "page" });
  const r = D.analyze({ pageUrl: "https://blog.example/post", frames: ["https://www.youtube.com/embed/dQw4w9WgXcQ?rel=0"] });
  assert.deepEqual(r.youtube, { id: "dQw4w9WgXcQ", from: "iframe" });
});

test("unsupportedReason", () => {
  assert.equal(D.unsupportedReason("https://x/v.mp4"), null);
  assert.match(D.unsupportedReason("blob:https://x/1"), /blob:/);
  assert.match(D.unsupportedReason("data:video/mp4;base64,AA"), /data:/);
  assert.match(D.unsupportedReason("ftp://x/v.mp4"), /http/);
});
