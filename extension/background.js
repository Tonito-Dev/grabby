// background.js — grabby browser extension service worker
// Intercepts user-initiated downloads and forwards them to the grabby WebSocket server.

const GRABBY_WS = "ws://localhost:9614/ws";

// ── WebSocket connection (with exponential backoff + message queue) ──────────

let ws = null;
let wsReady = false;
let reconnectAttempt = 0;
let reconnectTimer = null;
const pendingMessages = [];
const interceptedDownloadIds = new Map();
const cleanedUpIds = new Set();

function nextReconnectDelay() {
  const delays = [1000, 2000, 5000, 10000, 30000];
  const idx = Math.min(reconnectAttempt, delays.length - 1);
  return delays[idx];
}

function connectWS() {
  if (ws || reconnectTimer) return;

  try {
    ws = new WebSocket(GRABBY_WS);

    ws.onopen = () => {
      console.log("[grabby] Connected to grabby server");
      wsReady = true;
      reconnectAttempt = 0;
      const msgs = pendingMessages.splice(0);
      for (const msg of msgs) {
        ws.send(msg);
      }
    };

    ws.onclose = () => {
      console.log("[grabby] Disconnected from grabby server — retrying");
      wsReady = false;
      ws = null;
      scheduleReconnect();
    };

    ws.onerror = (err) => {
      console.warn("[grabby] WebSocket error:", err);
      // onerror is always followed by onclose, so reconnection is handled there
    };

    ws.onmessage = (event) => {
      try {
        const data = JSON.parse(event.data);
        handleServerMessage(data);
      } catch (_) {}
    };
  } catch (e) {
    console.warn("[grabby] Could not create WebSocket:", e);
    ws = null;
    wsReady = false;
    scheduleReconnect();
  }
}

function scheduleReconnect() {
  if (reconnectTimer) return;
  const delay = nextReconnectDelay();
  reconnectAttempt++;
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    connectWS();
  }, delay);
}

function sendToGrabby(payload) {
  const msg = JSON.stringify(payload);
  if (wsReady && ws) {
    ws.send(msg);
    return true;
  }
  connectWS();
  pendingMessages.push(msg);
  return false;
}

function cleanJunkFile(downloadId) {
  if (cleanedUpIds.has(downloadId)) return;
  cleanedUpIds.add(downloadId);
  chrome.downloads.remove(downloadId, () => {
    void chrome.runtime.lastError;
  });
}

function handleServerMessage(data) {
  if (data.type === "complete" && data.downloadId != null) {
    cleanJunkFile(data.downloadId);
  }
}

connectWS();

// ── Periodic sweep of stale intercepted download IDs ────────────────────────

setInterval(() => {
  const now = Date.now();
  for (const [id, ts] of interceptedDownloadIds) {
    if (now - ts > 120000) interceptedDownloadIds.delete(id);
  }
}, 60000);

// ── Clean up stale junk files from previous sessions ────────────────────────

chrome.downloads.search({}, (results) => {
  for (const dl of results) {
    if (dl.filename && dl.filename.includes(".grabby-pending")) {
      if (dl.state === "complete" || dl.state === "interrupted") {
        cleanJunkFile(dl.id);
      }
    }
  }
});

// ── Dedupe ───────────────────────────────────────────────────────────────────

const recentlyQueued = new Map();
const DEDUPE_TTL_MS = 5000;
const DEDUPE_MAX = 1024;

function shouldQueue(url) {
  const now = Date.now();
  for (const [k, t] of recentlyQueued) {
    if (now - t > DEDUPE_TTL_MS) recentlyQueued.delete(k);
  }
  if (recentlyQueued.has(url)) return false;
  recentlyQueued.set(url, now);
  if (recentlyQueued.size > DEDUPE_MAX) {
    const overflow = recentlyQueued.size - DEDUPE_MAX / 2;
    const it = recentlyQueued.keys();
    for (let i = 0; i < overflow; i++) {
      const k = it.next().value;
      if (k === undefined) break;
      recentlyQueued.delete(k);
    }
  }
  return true;
}

// ── Request interception (downloads API path) ────────────────────────────────

chrome.downloads.onDeterminingFilename.addListener((item, suggest) => {
  const url = item.finalUrl || item.url;
  const queued = queueDownload({
    url,
    filename: item.filename || item.suggestedFilename || "",
    headers: {},
    referer: item.referrer,
    downloadId: item.id,
  });

  if (!queued) {
    return;
  }

  interceptedDownloadIds.set(item.id, Date.now());
  const junkName = `.grabby-pending/grabby-${item.id}.part`;
  suggest({ filename: junkName, conflictAction: "overwrite" });
});

chrome.downloads.onChanged.addListener((delta) => {
  if (!interceptedDownloadIds.has(delta.id)) return;
  if (delta.state && (delta.state.current === "complete" || delta.state.current === "interrupted")) {
    cleanJunkFile(delta.id);
    interceptedDownloadIds.delete(delta.id);
  }
});

// ── Queueing ──────────────────────────────────────────────────────────────────

function queueDownload({ url, filename, headers, referer, downloadId }) {
  if (!url) return false;
  if (downloadId != null && interceptedDownloadIds.has(downloadId)) return false;
  if (!shouldQueue(url)) return false;

  const payload = {
    url,
    filename: filename || "",
    headers: headers || {},
    cookies: (headers && headers["Cookie"]) || "",
    referer: referer || (headers && headers["Referer"]) || "",
  };
  if (downloadId != null) payload.downloadId = downloadId;

  return sendToGrabby(payload);
}

// ── YouTube + manual add (popup / content script) ─────────────────────────────

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.type === "grabby_youtube_download") {
    const ok = queueDownload({
      url: message.url,
      filename: "",
      headers: message.headers || {},
    });
    sendResponse({ ok });
    return false;
  }
  if (message.type === "grabby_manual_add") {
    const ok = queueDownload({
      url: message.url,
      filename: "",
      headers: message.headers || {},
    });
    sendResponse({ ok });
    return false;
  }
  if (message.type === "grabby_status") {
    sendResponse({ connected: wsReady });
    return false;
  }
});

// ── Helpers ──────────────────────────────────────────────────────────────────
