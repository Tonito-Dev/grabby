// content_overlay.js
// Injects a floating download button over video/audio elements

(function () {
  "use strict";
  if (window.__grabbyOverlayInjected) return;
  window.__grabbyOverlayInjected = true;

  // ── Styles ──────────────────────────────────────────────────────────────────

  const style = document.createElement("style");
  style.textContent = `
    .grabby-btn {
      position: absolute;
      top: 10px;
      left: 10px;
      z-index: 2147483647;
      background: rgba(123, 97, 255, 0.92);
      color: #fff;
      border: none;
      border-radius: 8px;
      padding: 6px 12px;
      font-size: 13px;
      font-weight: 700;
      font-family: system-ui, sans-serif;
      cursor: pointer;
      display: flex;
      align-items: center;
      gap: 6px;
      box-shadow: 0 2px 12px rgba(0,0,0,0.4);
      opacity: 0;
      transition: opacity 0.2s ease, transform 0.2s ease;
      transform: translateY(-4px);
      pointer-events: none;
      white-space: nowrap;
      user-select: none;
    }

    .grabby-btn.visible {
      opacity: 1;
      transform: translateY(0);
      pointer-events: all;
    }

    .grabby-btn:hover {
      background: rgba(100, 75, 220, 0.97);
    }

    .grabby-btn.success {
      background: rgba(0, 170, 85, 0.95);
    }

    .grabby-btn.error {
      background: rgba(255, 60, 80, 0.95);
    }

    /* Wrapper we place around the media element */
    .grabby-wrapper {
      position: relative;
      display: inline-block;
      line-height: 0;
    }
  `;
  document.head.appendChild(style);

  // ── Track wrapped elements to avoid duplicates ───────────────────────────────

  const wrapped = new WeakSet();

  // ── Main: scan for media and wrap them ──────────────────────────────────────

  function scanAndWrap() {
    // Video and audio elements
    document.querySelectorAll("video, audio").forEach(wrapMediaElement);

    // Direct download links
    document.querySelectorAll("a[href]").forEach(wrapAnchor);
  }

  // ── Wrap a <video> or <audio> element ───────────────────────────────────────

  function wrapMediaElement(el) {
    if (wrapped.has(el)) return;

    const src = getMediaSrc(el);
    if (!src) return;

    wrapped.add(el);

    const btn = createButton(src, el.tagName.toLowerCase());

    // Show button on hover over the element
    el.addEventListener("mouseenter", () => btn.classList.add("visible"));
    el.addEventListener("mouseleave", (e) => {
      // Keep visible if cursor moves to button itself
      if (!btn.contains(e.relatedTarget)) {
        btn.classList.remove("visible");
      }
    });
    btn.addEventListener("mouseleave", (e) => {
      if (e.relatedTarget !== el) {
        btn.classList.remove("visible");
      }
    });

    // Position button absolutely over the element
    positionButton(btn, el);
  }

  // ── Wrap a downloadable <a> tag ─────────────────────────────────────────────

  function wrapAnchor(el) {
    if (wrapped.has(el)) return;
    if (!isDownloadableHref(el.href)) return;
    if (el.closest(".grabby-wrapper")) return;

    wrapped.add(el);

    // Add a small inline icon button next to the link
    const btn = document.createElement("button");
    btn.className = "grabby-btn visible";
    btn.style.position = "relative";
    btn.style.display = "inline-flex";
    btn.style.top = "0";
    btn.style.left = "4px";
    btn.style.fontSize = "11px";
    btn.style.padding = "3px 8px";
    btn.style.verticalAlign = "middle";
    btn.innerHTML = "⬇ grabby";
    btn.title = "Download with grabby";

    btn.addEventListener("click", (e) => {
      e.preventDefault();
      e.stopPropagation();
      triggerDownload(el.href, btn);
    });

    el.insertAdjacentElement("afterend", btn);
  }

  // ── Create floating button and attach to document ────────────────────────────

  function createButton(src, type) {
    const btn = document.createElement("button");
    btn.className = "grabby-btn";
    btn.innerHTML = `⬇ <span>${type === "audio" ? "Download Audio" : "Download Video"}</span>`;
    btn.title = "Download with grabby";

    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      e.preventDefault();
      triggerDownload(src, btn);
    });

    document.body.appendChild(btn);
    return btn;
  }

  // ── Position button over the media element ───────────────────────────────────

  function positionButton(btn, el) {
    function reposition() {
      const rect = el.getBoundingClientRect();
      if (rect.width === 0) return; // element not visible yet

      btn.style.top = `${rect.top + window.scrollY + 10}px`;
      btn.style.left = `${rect.left + window.scrollX + 10}px`;
    }

    reposition();

    // Keep repositioned on scroll and resize
    window.addEventListener("scroll", reposition, { passive: true });
    window.addEventListener("resize", reposition, { passive: true });

    // Also watch if the element moves (e.g. lazy layout shifts)
    const ro = new ResizeObserver(reposition);
    ro.observe(el);
  }

  // ── Send download to grabby via background script ────────────────────────────

  function triggerDownload(url, btn) {
    const original = btn.innerHTML;
    btn.innerHTML = "⏳ Sending...";
    btn.classList.add("success");

    chrome.runtime.sendMessage(
      {
        type: "grabby_manual_add",
        url,
        headers: {
          Referer: location.href,
          "User-Agent": navigator.userAgent,
        },
      },
      (response) => {
        if (chrome.runtime.lastError || !response?.ok) {
          btn.innerHTML = "✗ grabby not running";
          btn.classList.remove("success");
          btn.classList.add("error");
        } else {
          btn.innerHTML = "✓ Downloading!";
        }

        setTimeout(() => {
          btn.innerHTML = original;
          btn.classList.remove("success", "error");
        }, 3000);
      },
    );
  }

  // ── Helpers ──────────────────────────────────────────────────────────────────

  function getMediaSrc(el) {
    // Direct src attribute
    if (el.src && el.src.startsWith("http")) return el.src;

    // <source> child elements (pick highest res if multiple)
    const sources = el.querySelectorAll("source[src]");
    if (sources.length > 0) return sources[0].src;

    // currentSrc set by the browser after it picks a source
    if (el.currentSrc && el.currentSrc.startsWith("http")) return el.currentSrc;

    return null;
  }

  const DOWNLOAD_EXTS = new Set([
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
    "zip",
    "xz",
    "tar",
    "rar",
    "7z",
    "tar",
    "gz",
    "pdf",
    "epub",
    "exe",
    "deb",
    "apk",
    "iso",
  ]);

  function isDownloadableHref(href) {
    if (!href) return false;
    try {
      const ext = new URL(href).pathname.split(".").pop().toLowerCase();
      return DOWNLOAD_EXTS.has(ext);
    } catch (_) {
      return false;
    }
  }

  // ── Observe DOM for dynamically added media ───────────────────────────────────

  const observer = new MutationObserver(() => scanAndWrap());
  observer.observe(document.body, { subtree: true, childList: true });

  // Initial scan
  scanAndWrap();

  // Re-scan after page fully loads (some players add video late)
  window.addEventListener("load", scanAndWrap);
})();
