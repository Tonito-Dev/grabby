// content_youtube.js — injected into YouTube pages
// Detects when the user is watching a video and shows the grabby download button
// overlaid on the upper-right corner of the video player.

(function () {
  "use strict";

  if (window.__grabbyInjected) return;
  window.__grabbyInjected = true;

  let lastURL = "";
  let buttonInjected = false;

  // ── Inject styles once ─────────────────────────────────────────────────────

  const style = document.createElement("style");
  style.textContent = `
    #grabby-btn {
      position: absolute;
      top: 12px;
      right: 12px;
      z-index: 2147483647;
      background: rgba(123, 97, 255, 0.92);
      color: #fff;
      border: none;
      border-radius: 8px;
      padding: 8px 16px;
      font-size: 14px;
      font-weight: 700;
      font-family: system-ui, sans-serif;
      cursor: pointer;
      display: flex;
      align-items: center;
      gap: 6px;
      box-shadow: 0 2px 12px rgba(0, 0, 0, 0.5);
      opacity: 0;
      transition: opacity 0.2s ease, background 0.2s ease;
      pointer-events: none;
      white-space: nowrap;
      user-select: none;
    }

    #grabby-btn.visible {
      opacity: 1;
      pointer-events: all;
    }

    #grabby-btn:hover {
      background: rgba(100, 75, 220, 0.97);
    }

    #grabby-btn.success {
      background: rgba(0, 170, 85, 0.95) !important;
      opacity: 1;
      pointer-events: all;
    }
  `;
  document.head.appendChild(style);

  // ── SPA navigation observer ────────────────────────────────────────────────

  const observer = new MutationObserver(() => {
    if (location.href !== lastURL) {
      lastURL = location.href;
      buttonInjected = false;
      onNavigate();
    }
  });
  observer.observe(document.body, { subtree: true, childList: true });
  onNavigate();

  function onNavigate() {
    if (!isVideoPage()) return;
    waitForElement("#movie_player", 8000).then(injectButton).catch(() => {});
  }

  // ── Inject button onto the video player ────────────────────────────────────

  function injectButton() {
    if (buttonInjected) return;
    if (document.getElementById("grabby-btn")) return;

    const player = document.querySelector("#movie_player");
    if (!player) return;

    // Ensure the player is a positioning context
    const pos = getComputedStyle(player).position;
    if (pos === "static") {
      player.style.position = "relative";
    }

    const btn = document.createElement("button");
    btn.id = "grabby-btn";
    btn.textContent = "⬇ Download";
    btn.title = "Download with grabby";

    // Show on player hover, hide when cursor leaves
    player.addEventListener("mouseenter", () => {
      if (!btn.classList.contains("success")) {
        btn.classList.add("visible");
      }
    });
    player.addEventListener("mouseleave", () => {
      btn.classList.remove("visible");
    });

    btn.addEventListener("click", () => {
      const url = location.href;
      chrome.runtime.sendMessage({
        type: "grabby_youtube_download",
        url,
        headers: {
          "User-Agent": navigator.userAgent,
          "Referer": url,
        },
      });

      btn.textContent = "✓ Sent to grabby!";
      btn.classList.add("success");
      setTimeout(() => {
        btn.textContent = "⬇ Download";
        btn.classList.remove("success");
      }, 3000);
    });

    player.appendChild(btn);
    buttonInjected = true;
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  function isVideoPage() {
    return location.pathname === "/watch" && location.search.includes("v=");
  }

  function waitForElement(selector, timeout = 5000) {
    return new Promise((resolve, reject) => {
      const el = document.querySelector(selector);
      if (el) return resolve(el);

      const obs = new MutationObserver(() => {
        const found = document.querySelector(selector);
        if (found) {
          obs.disconnect();
          resolve(found);
        }
      });
      obs.observe(document.body, { subtree: true, childList: true });
      setTimeout(() => {
        obs.disconnect();
        reject(new Error(`Timeout waiting for ${selector}`));
      }, timeout);
    });
  }
})();
