// background.js — grabby browser extension service worker
// Intercepts HTTP downloads and forwards them to the grabby WebSocket server.

const GODM_WS = "ws://localhost:9614/ws";
const GODM_PING = "http://localhost:9614/ping";

// MIME types that indicate a downloadable file
const DOWNLOAD_MIME_TYPES = new Set([
  "application/octet-stream",
  "application/zip",
  "application/x-zip-compressed",
  "application/x-rar-compressed",
  "application/x-7z-compressed",
  "application/x-tar",
  "application/gzip",
  "application/x-bzip2",
  "application/pdf",
  "application/x-msdownload",
  "application/vnd.android.package-archive",
  "video/mp4",
  "video/x-msvideo",
  "video/x-matroska",
  "video/webm",
  "audio/mpeg",
  "audio/flac",
  "audio/x-wav",
  "image/iso",
  "application/x-iso9660-image",
]);

// File extensions that should always be intercepted
const DOWNLOAD_EXTENSIONS = new Set([
  "zip",
  "rar",
  "7z",
  "tar",
  "gz",
  "bz2",
  "xz",
  "exe",
  "msi",
  "deb",
  "rpm",
  "apk",
  "dmg",
  "iso",
  "mp4",
  "mkv",
  "avi",
  "mov",
  "webm",
  "flv",
  "mp3",
  "flac",
  "wav",
  "ogg",
  "aac",
  "pdf",
  "epub",
  "mobi",
  "torrent",
]);

// ── WebSocket connection (with exponential backoff) ──────────────────────────

let ws = null;
let wsReady = false;
let pendingMessages = [];
let reconnectAttempt = 0;

function nextReconnectDelay() {
  const delays = [1000, 2000, 5000, 10000, 30000];
  const idx = Math.min(reconnectAttempt, delays.length - 1);
  return delays[idx];
}

function connectWS() {
  try {
    ws = new WebSocket(GODM_WS);

    ws.onopen = () => {
      console.log("[grabby] Connected to grabby server");
      wsReady = true;
      reconnectAttempt = 0;
      for (const msg of pendingMessages) {
        ws.send(msg);
      }
      pendingMessages = [];
    };

    ws.onclose = () => {
      console.log("[grabby] Disconnected from grabby server — retrying");
      wsReady = false;
      ws = null;
      const delay = nextReconnectDelay();
      reconnectAttempt++;
      setTimeout(connectWS, delay);
    };

    ws.onerror = (err) => {
      console.warn("[grabby] WebSocket error:", err);
    };

    ws.onmessage = (event) => {
      try {
        const data = JSON.parse(event.data);
        console.log("[grabby] Server msg:", data);
        handleServerMessage(data);
      } catch (_) {}
    };
  } catch (e) {
    console.warn("[grabby] Could not connect to grabby:", e);
    const delay = nextReconnectDelay();
    reconnectAttempt++;
    setTimeout(connectWS, delay);
  }
}

function sendToGodm(payload) {
  const msg = JSON.stringify(payload);
  if (wsReady && ws) {
    ws.send(msg);
  } else {
    pendingMessages.push(msg);
    if (!ws) connectWS();
  }
}

function handleServerMessage(data) {
  // If the server confirms a download finished, drop the junk file
  if (data.type === "complete" && data.downloadId != null) {
    chrome.downloads.remove(data.downloadId, () => {
      void chrome.runtime.lastError;
    });
  }
}

connectWS();

// ── Dedupe ────────────────────────────────────────────────────────────────────

const recentlyQueued = new Map(); // url -> timestamp ms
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

// ── Request interception (webRequest path) ────────────────────────────────────

const pendingRequests = new Map();
const PENDING_MAX = 1000;

chrome.webRequest.onSendHeaders.addListener(
  (details) => {
    pendingRequests.set(details.requestId, {
      url: details.url,
      requestHeaders: details.requestHeaders,
    });
    if (pendingRequests.size > PENDING_MAX) {
      const overflow = pendingRequests.size - PENDING_MAX / 2;
      const it = pendingRequests.keys();
      for (let i = 0; i < overflow; i++) {
        const k = it.next().value;
        if (k === undefined) break;
        pendingRequests.delete(k);
      }
    }
  },
  { urls: ["<all_urls>"] },
  ["requestHeaders", "extraHeaders"],
);

chrome.webRequest.onHeadersReceived.addListener(
  (details) => {
    const contentType =
      getHeader(details.responseHeaders, "content-type") || "";
    const contentDisposition =
      getHeader(details.responseHeaders, "content-disposition") || "";
    const url = details.url;

    const isAttachment = contentDisposition
      .toLowerCase()
      .includes("attachment");
    const isDownloadMime = DOWNLOAD_MIME_TYPES.has(
      contentType.split(";")[0].trim().toLowerCase(),
    );
    const hasDownloadExt = hasDownloadableExtension(url);

    if (!(isAttachment || isDownloadMime || hasDownloadExt)) return;

    const reqInfo = pendingRequests.get(details.requestId) || {};
    const headers = {};
    for (const h of reqInfo.requestHeaders || []) {
      headers[h.name] = h.value;
    }

    const filename = extractFilename(contentDisposition, url);
    queueDownload({ url, filename, headers });
    pendingRequests.delete(details.requestId);
  },
  { urls: ["<all_urls>"] },
  ["responseHeaders", "extraHeaders"],
);

// ── Request interception (downloads API path — the real canceller) ────────────

chrome.downloads.onDeterminingFilename.addListener((item, suggest) => {
  // Forward to grabby
  const url = item.finalUrl || item.url;
  queueDownload({
    url,
    filename: item.filename || item.suggestedFilename || "",
    headers: {},
    referer: item.referrer,
    downloadId: item.id,
  });

  // Rename the in-flight browser download to a hidden junk path so even if the
  // browser finishes writing, the file won't pollute the user's Downloads dir.
  const junkName = `.grabby-pending/grabby-${item.id}.part`;
  suggest({ filename: junkName, conflictAction: "overwrite" });
});

// When a renamed junk download completes (or fails), delete it.
chrome.downloads.onChanged.addListener((delta) => {
  if (delta.state && (delta.state.current === "complete" || delta.state.current === "interrupted")) {
    chrome.downloads.remove(delta.id, () => {
      void chrome.runtime.lastError;
    });
  }
});

// ── Queueing ──────────────────────────────────────────────────────────────────

function queueDownload({ url, filename, headers, referer, downloadId }) {
  if (!url) return;
  if (!shouldQueue(url)) return;

  const payload = {
    url,
    filename: filename || "",
    headers: headers || {},
    cookies: (headers && headers["Cookie"]) || "",
    referer: referer || (headers && headers["Referer"]) || "",
  };
  if (downloadId != null) payload.downloadId = downloadId;

  sendToGodm(payload);
}

// ── YouTube + manual add (popup / content script) ─────────────────────────────

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.type === "grabby_youtube_download") {
    queueDownload({
      url: message.url,
      filename: "",
      headers: message.headers || {},
    });
    sendResponse({ ok: true });
  }
  if (message.type === "grabby_manual_add") {
    queueDownload({ url: message.url, filename: "", headers: {} });
    sendResponse({ ok: true });
  }
  return true;
});

// ── Helpers ──────────────────────────────────────────────────────────────────

function getHeader(headers, name) {
  if (!headers) return null;
  const lower = name.toLowerCase();
  for (const h of headers) {
    if (h.name.toLowerCase() === lower) return h.value;
  }
  return null;
}

function hasDownloadableExtension(url) {
  try {
    const path = new URL(url).pathname;
    const ext = path.split(".").pop().toLowerCase().split("?")[0];
    return DOWNLOAD_EXTENSIONS.has(ext);
  } catch (_) {
    return false;
  }
}

function extractFilename(contentDisposition, url) {
  if (contentDisposition) {
    const match = contentDisposition.match(
      /filename\*?=["']?(?:UTF-8'')?([^"';\r\n]+)/i,
    );
    if (match) {
      try {
        return decodeURIComponent(match[1].trim());
      } catch (_) {
        return match[1].trim();
      }
    }
  }
  try {
    const path = new URL(url).pathname;
    const name = path.split("/").pop();
    if (name && name.includes(".")) return decodeURIComponent(name);
  } catch (_) {}
  return "";
}
