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

// ── WebSocket connection ──────────────────────────────────────────────────────

let ws = null;
let wsReady = false;
let pendingMessages = [];

function connectWS() {
  try {
    ws = new WebSocket(GODM_WS);

    ws.onopen = () => {
      console.log("[grabby] Connected to grabby server");
      wsReady = true;
      // Flush any messages that queued up before connection
      for (const msg of pendingMessages) {
        ws.send(msg);
      }
      pendingMessages = [];
    };

    ws.onclose = () => {
      console.log("[grabby] Disconnected from grabby server — retrying in 5s");
      wsReady = false;
      ws = null;
      setTimeout(connectWS, 5000);
    };

    ws.onerror = (err) => {
      console.warn("[grabby] WebSocket error:", err);
    };

    ws.onmessage = (event) => {
      try {
        const data = JSON.parse(event.data);
        console.log("[grabby] Server ack:", data);
      } catch (_) {}
    };
  } catch (e) {
    console.warn("[grabby] Could not connect to grabby:", e);
    setTimeout(connectWS, 5000);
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

// Start connection when extension loads
connectWS();

// ── Request interception ──────────────────────────────────────────────────────

// Map of requestId -> request details (to correlate request headers with response)
const pendingRequests = new Map();

// Capture outgoing request headers (for cookies, auth, etc.)
chrome.webRequest.onSendHeaders.addListener(
  (details) => {
    pendingRequests.set(details.requestId, {
      url: details.url,
      requestHeaders: details.requestHeaders,
    });
    // Clean up old entries to avoid memory leak
    if (pendingRequests.size > 500) {
      const firstKey = pendingRequests.keys().next().value;
      pendingRequests.delete(firstKey);
    }
  },
  { urls: ["<all_urls>"] },
  ["requestHeaders", "extraHeaders"],
);

// Intercept responses to detect downloads
chrome.webRequest.onHeadersReceived.addListener(
  (details) => {
    // Only intercept main resource or sub-resource requests (not images/scripts)
    if (
      details.type !== "main_frame" &&
      details.type !== "sub_frame" &&
      details.type !== "xmlhttprequest" &&
      details.type !== "other"
    ) {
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

      if (isAttachment || isDownloadMime || hasDownloadExt) {
        const reqInfo = pendingRequests.get(details.requestId) || {};

        // Build headers map from request headers
        const headers = {};
        for (const h of reqInfo.requestHeaders || []) {
          headers[h.name] = h.value;
        }

        // Extract filename from Content-Disposition or URL
        const filename = extractFilename(contentDisposition, url);

        sendToGodm({
          url: details.url,
          filename,
          headers,
          cookies: headers["Cookie"] || "",
        });

        pendingRequests.delete(details.requestId);
      }
    }
  },
  { urls: ["<all_urls>"] },
  ["responseHeaders"],
);

// ── YouTube detection ─────────────────────────────────────────────────────────

// Listen for messages from the YouTube content script
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message.type === "grabby_youtube_download") {
    sendToGodm({
      url: message.url,
      filename: "",
      headers: message.headers || {},
    });
    sendResponse({ ok: true }); // ✅ add this
  }
  if (message.type === "grabby_manual_add") {
    sendToGodm({ url: message.url, filename: "", headers: {} });
    sendResponse({ ok: true }); // ✅ add this
  }
  return true; // ✅ keeps the message channel open for async response
});
// ── Helpers ───────────────────────────────────────────────────────────────────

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
  // Try Content-Disposition header first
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

  // Fall back to URL path
  try {
    const path = new URL(url).pathname;
    const name = path.split("/").pop();
    if (name && name.includes(".")) return decodeURIComponent(name);
  } catch (_) {}

  return "";
}
