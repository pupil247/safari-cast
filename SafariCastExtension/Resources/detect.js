/* SafariCast — media detection.
 * Pure functions (testable in Node) + a DOM collector used in the page.
 * Loaded as a content script and also injected via scripting.executeScript. */
(function (root) {
  "use strict";

  const MEDIA_EXT = /\.(m3u8|mpd|mp4|m4v|webm|mov|mkv|mp3|m4a|aac|ogg|oga|opus|flac|wav)(?=$|[?#])/i;
  const YT_ID = /^[A-Za-z0-9_-]{11}$/;

  function youTubeVideoId(href) {
    let u;
    try { u = new URL(href); } catch (e) { return null; }
    let host = u.hostname.toLowerCase();
    if (host.startsWith("www.")) host = host.slice(4);
    const parts = u.pathname.split("/").filter(Boolean);
    let id = null;
    if (host === "youtu.be") {
      id = parts[0] || null;
    } else if (host === "youtube.com" || host.endsWith(".youtube.com") || host === "youtube-nocookie.com") {
      if (parts[0] === "watch") id = u.searchParams.get("v");
      else if (parts.length >= 2 && ["shorts", "embed", "live", "v"].includes(parts[0])) id = parts[1];
    }
    return id && YT_ID.test(id) ? id : null;
  }

  function kindOf(url) {
    const m = String(url).match(MEDIA_EXT);
    if (m) {
      const ext = m[1].toLowerCase();
      if (ext === "m3u8") return "hls";
      if (ext === "mpd") return "dash";
      if (["mp3", "m4a", "aac", "ogg", "oga", "opus", "flac", "wav"].includes(ext)) return "audio";
      return "file";
    }
    if (/m3u8/i.test(url)) return "hls";
    return "unknown";
  }

  /** Returns null if castable, or a French explanation if not. */
  function unsupportedReason(url) {
    const lower = String(url).toLowerCase();
    if (lower.startsWith("blob:"))
      return "lien blob: — la vidéo est assemblée par le lecteur à l'intérieur de l'onglet (Media Source Extensions); le Chromecast ne peut pas y accéder. SafariCast cherche alors le manifeste HLS/DASH chargé par la page.";
    if (lower.startsWith("data:")) return "lien data: intégré à la page";
    if (lower.startsWith("mediastream:")) return "flux de capture en direct";
    if (!/^https?:\/\//.test(lower)) return "pas un lien http(s)";
    return null;
  }

  function absolutize(url, base) {
    if (!url) return null;
    const s = String(url).trim();
    if (!s) return null;
    if (/^(blob|data|mediastream):/i.test(s)) return s;
    try { return new URL(s, base).href; } catch (e) { return null; }
  }

  const KIND_RANK = { hls: 0, dash: 1, file: 2, audio: 3, unknown: 4 };
  const SOURCE_RANK = { "video-playing": 0, video: 1, source: 2, network: 3, meta: 4, link: 5 };

  /**
   * snapshot = {
   *   pageUrl, title,
   *   videos: [{ src, currentSrc, sources: [{src,type}], paused, poster, tag }],
   *   resources: [url, ...],   // performance resource entries
   *   links: [url, ...],       // <a href> pointing to media files
   *   meta: [url, ...],        // og:video etc.
   *   frames: [url, ...]       // iframe src (for embedded YouTube)
   * }
   */
  function analyze(snapshot) {
    const base = snapshot.pageUrl;
    const result = { youtube: null, candidates: [], skipped: [], title: snapshot.title || "" };

    const ytPage = youTubeVideoId(base);
    if (ytPage) result.youtube = { id: ytPage, from: "page" };
    else {
      for (const f of snapshot.frames || []) {
        const id = youTubeVideoId(absolutize(f, base) || "");
        if (id) { result.youtube = { id, from: "iframe" }; break; }
      }
    }

    const seen = new Map();
    function add(raw, source, extra) {
      const url = absolutize(raw, base);
      if (!url) return;
      const reason = unsupportedReason(url);
      if (reason) {
        if (!result.skipped.some((s) => s.url === url)) result.skipped.push({ url, reason, source });
        return;
      }
      const kind = (extra && extra.type && /mpegurl/i.test(extra.type)) ? "hls"
        : (extra && extra.type && /dash/i.test(extra.type)) ? "dash" : kindOf(url);
      // Only keep network/link/meta URLs that look like media; element sources are kept regardless.
      if (["network", "link", "meta"].includes(source) && kind === "unknown") return;
      // Skip HLS/DASH sub-playlists and segments when picked up from the network.
      if (source === "network" && /\.(ts|m4s|aac)(\?|$)/i.test(url)) return;
      const prev = seen.get(url);
      const cand = {
        url, kind, source,
        poster: (extra && extra.poster) || null,
        rank: SOURCE_RANK[source] * 10 + KIND_RANK[kind],
      };
      if (!prev || cand.rank < prev.rank) seen.set(url, cand);
    }

    for (const v of snapshot.videos || []) {
      const playing = v.paused === false;
      const src = v.currentSrc || v.src;
      if (src) add(src, playing ? "video-playing" : "video", { poster: v.poster });
      for (const s of v.sources || []) add(s.src, "source", { type: s.type, poster: v.poster });
    }
    for (const u of snapshot.meta || []) add(u, "meta");
    // Network entries: newest last; prefer master playlists over variants.
    for (const u of snapshot.resources || []) add(u, "network");
    for (const u of snapshot.links || []) add(u, "link");

    let list = Array.from(seen.values());
    // Among HLS URLs found on the network, prefer ones named like a master playlist.
    list.forEach((c) => {
      if (c.source !== "network" || c.kind !== "hls") return;
      if (/master/i.test(c.url)) c.rank -= 2;
      else if (/playlist|manifest|\/index\.m3u8/i.test(c.url)) c.rank -= 1;
    });
    list.sort((a, b) => a.rank - b.rank);
    result.candidates = list.map(({ rank, ...rest }) => rest);
    return result;
  }

  /** Collects a snapshot from a live document (runs in the page). */
  function collectSnapshot(doc, win) {
    const videos = Array.from(doc.querySelectorAll("video, audio")).map((v) => ({
      tag: v.tagName.toLowerCase(),
      src: v.getAttribute("src") ? v.src : "",
      currentSrc: v.currentSrc || "",
      paused: v.paused,
      poster: v.poster || null,
      sources: Array.from(v.querySelectorAll("source")).map((s) => ({ src: s.src || s.getAttribute("src"), type: s.type || "" })),
    }));
    let resources = [];
    try {
      resources = (win.performance.getEntriesByType("resource") || [])
        .map((e) => e.name)
        .filter((n) => MEDIA_EXT.test(n) || /m3u8/i.test(n));
    } catch (e) { /* ignore */ }
    const links = Array.from(doc.querySelectorAll("a[href]"))
      .map((a) => a.href)
      .filter((h) => MEDIA_EXT.test(h))
      .slice(0, 50);
    const meta = Array.from(doc.querySelectorAll(
      'meta[property="og:video"], meta[property="og:video:url"], meta[property="og:video:secure_url"], meta[name="twitter:player:stream"]'
    )).map((m) => m.content).filter(Boolean);
    const frames = Array.from(doc.querySelectorAll("iframe[src]")).map((f) => f.src);
    return { pageUrl: doc.location ? doc.location.href : win.location.href, title: doc.title, videos, resources, links, meta, frames };
  }

  function detectInPage() {
    return analyze(collectSnapshot(document, window));
  }

  const api = { youTubeVideoId, kindOf, unsupportedReason, analyze, collectSnapshot, detectInPage };
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.SafariCastDetect = api;
})(typeof globalThis !== "undefined" ? globalThis : this);
