/* SafariCast popup */
(function () {
  "use strict";
  const $ = (id) => document.getElementById(id);
  const state = { tabId: null, title: "", detection: null, busy: false };

  function setStatus(text, kind) {
    const el = $("status");
    el.textContent = text || "";
    el.className = "status" + (kind ? " " + kind : "");
  }

  function native(payload) {
    return browser.runtime.sendMessage({ target: "native", ...payload }).then((reply) => {
      if (!reply) throw new Error("Pas de réponse de l'app SafariCast");
      if (!reply.ok) {
        const e = new Error(reply.error || "Erreur inconnue");
        e.code = reply.code;
        throw e;
      }
      return reply;
    });
  }

  // ---------- Devices ----------
  async function loadDevices() {
    const select = $("device");
    select.innerHTML = '<option value="">Recherche…</option>';
    const stored = await browser.storage.local.get(["lastDevice", "manualDevices"]);
    const manual = stored.manualDevices || [];
    let devices = [];
    try {
      const reply = await native({ action: "discover", timeout: 3 });
      devices = reply.devices || [];
    } catch (e) {
      setStatus(e.message, "error");
    }
    const all = devices.concat(manual.map((ip) => ({ id: "ip:" + ip, name: ip + " (manuel)" })));
    select.innerHTML = "";
    if (all.length === 0) {
      select.innerHTML = '<option value="">Aucun Chromecast trouvé</option>';
    }
    for (const d of all) {
      const o = document.createElement("option");
      o.value = d.id;
      o.textContent = d.model ? `${d.name} — ${d.model}` : d.name;
      select.appendChild(o);
    }
    if (stored.lastDevice && all.some((d) => d.id === stored.lastDevice)) select.value = stored.lastDevice;
    updateButtons();
  }

  async function addManualIp() {
    const ip = $("ip").value.trim();
    if (!ip) return;
    const stored = await browser.storage.local.get("manualDevices");
    const list = new Set(stored.manualDevices || []);
    list.add(ip);
    await browser.storage.local.set({ manualDevices: Array.from(list), lastDevice: "ip:" + ip });
    $("ip").value = "";
    await loadDevices();
  }

  // ---------- Detection ----------
  function mergeFrames(results) {
    const merged = { youtube: null, candidates: [], skipped: [] };
    const seen = new Set();
    for (const r of results) {
      const d = r && r.result;
      if (!d) continue;
      if (!merged.youtube && d.youtube) merged.youtube = d.youtube;
      for (const c of d.candidates || []) {
        if (!seen.has(c.url)) { seen.add(c.url); merged.candidates.push(c); }
      }
      for (const s of d.skipped || []) merged.skipped.push(s);
    }
    return merged;
  }

  async function detect() {
    const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
    if (!tab) throw new Error("Aucun onglet actif");
    state.tabId = tab.id;
    state.title = tab.title || "";
    // Page URL alone is enough for YouTube, even if injection is refused.
    const fallbackYt = tab.url ? SafariCastDetect.youTubeVideoId(tab.url) : null;
    const runIn = async (allFrames) => {
      const target = { tabId: tab.id, allFrames };
      await browser.scripting.executeScript({ target, files: ["detect.js"] });
      return browser.scripting.executeScript({
        target,
        func: () => (globalThis.SafariCastDetect ? globalThis.SafariCastDetect.detectInPage() : null),
      });
    };
    try {
      let results;
      try {
        results = await runIn(true);
      } catch (e) {
        // Some cross-origin frames may refuse injection: fall back to the top frame only.
        results = await runIn(false);
      }
      const merged = mergeFrames(results || []);
      if (!merged.youtube && fallbackYt) merged.youtube = { id: fallbackYt, from: "page" };
      return merged;
    } catch (e) {
      return {
        youtube: fallbackYt ? { id: fallbackYt, from: "page" } : null,
        candidates: [],
        skipped: [],
        error: "Accès à la page refusé (" + (e && e.message ? e.message : e) + "). Autorisez SafariCast sur ce site.",
      };
    }
  }

  function renderDetection(d) {
    state.detection = d;
    const list = $("media-list");
    list.innerHTML = "";
    const options = [];
    if (d.youtube) options.push({ value: "yt:" + d.youtube.id, badge: "YouTube", cls: "yt", text: d.youtube.id });
    for (const c of d.candidates) options.push({ value: "url:" + c.url, badge: c.kind, text: c.url, poster: c.poster });
    if (options.length === 0) {
      list.innerHTML = '<p class="muted">Aucune vidéo diffusable trouvée. Lancez la lecture puis rouvrez SafariCast, ou collez un lien ci-dessous.</p>';
    }
    options.forEach((o, i) => {
      const row = document.createElement("label");
      row.className = "item";
      const input = document.createElement("input");
      input.type = "radio";
      input.name = "media";
      input.value = o.value;
      input.checked = i === 0;
      input.addEventListener("change", updateButtons);
      const span = document.createElement("span");
      const badge = document.createElement("span");
      badge.className = "badge" + (o.cls ? " " + o.cls : "");
      badge.textContent = o.badge;
      span.appendChild(badge);
      span.appendChild(document.createTextNode(o.text.length > 140 ? o.text.slice(0, 137) + "…" : o.text));
      span.title = o.text;
      row.appendChild(input);
      row.appendChild(span);
      list.appendChild(row);
    });
    const skipped = $("skipped");
    skipped.textContent = "";
    if (d.error) skipped.textContent = d.error;
    else if (d.skipped && d.skipped.length && d.candidates.length === 0) {
      skipped.textContent = "Ignoré : " + d.skipped[0].reason;
    }
    updateButtons();
  }

  function selectedMedia() {
    const manual = $("url").value.trim();
    if (manual) {
      const yt = SafariCastDetect.youTubeVideoId(manual);
      return yt ? { youtubeId: yt } : { url: manual };
    }
    const checked = document.querySelector('input[name="media"]:checked');
    if (!checked) return null;
    if (checked.value.startsWith("yt:")) return { youtubeId: checked.value.slice(3) };
    const url = checked.value.slice(4);
    const cand = (state.detection.candidates || []).find((c) => c.url === url);
    return { url, poster: cand && cand.poster ? cand.poster : undefined };
  }

  function updateButtons() {
    const device = $("device").value;
    const hasMedia = !!selectedMedia();
    $("cast").disabled = state.busy || !device || !hasMedia;
    for (const id of ["play", "pause", "stop"]) $(id).disabled = state.busy || !device;
  }

  async function run(label, fn) {
    state.busy = true;
    updateButtons();
    setStatus(label + "…");
    try {
      const reply = await fn();
      setStatus(describe(reply), "ok");
    } catch (e) {
      setStatus(e.message, "error");
    } finally {
      state.busy = false;
      updateButtons();
    }
  }

  function describe(r) {
    if (r.stopped) return "Arrêté.";
    if (r.youtube) return "Envoyé à YouTube sur le Chromecast.";
    const states = { PLAYING: "Lecture", PAUSED: "En pause", BUFFERING: "Chargement", IDLE: "Inactif" };
    const st = r.playerState ? states[r.playerState] || r.playerState : "OK";
    return `${st}${r.app ? " — " + r.app : ""}`;
  }

  async function cast() {
    const device = $("device").value;
    const media = selectedMedia();
    if (!device || !media) return;
    await browser.storage.local.set({ lastDevice: device });
    await run("Diffusion", () => native({ action: "cast", device, title: state.title, ...media }));
  }

  function control(command) {
    const device = $("device").value;
    if (!device) return;
    const labels = { play: "Lecture", pause: "Pause", stop: "Arrêt" };
    return run(labels[command], () => native({ action: "control", device, command }));
  }

  // ---------- Init ----------
  document.addEventListener("DOMContentLoaded", async () => {
    $("version").textContent = "v" + browser.runtime.getManifest().version;
    $("refresh").addEventListener("click", loadDevices);
    $("add-ip").addEventListener("click", addManualIp);
    $("device").addEventListener("change", updateButtons);
    $("url").addEventListener("input", updateButtons);
    $("cast").addEventListener("click", cast);
    $("play").addEventListener("click", () => control("play"));
    $("pause").addEventListener("click", () => control("pause"));
    $("stop").addEventListener("click", () => control("stop"));
    detect().then(renderDetection).catch((e) => renderDetection({ youtube: null, candidates: [], skipped: [], error: e.message }));
    loadDevices();
  });
})();
