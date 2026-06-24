// content_youtube.js — injected into YouTube pages
// Detects YouTube watch/shorts pages and shows a grabby download button over
// the active player. The button sends the page URL to grabby so yt-dlp can
// resolve the actual media streams.

(function () {
  "use strict";

  if (window.__grabbyInjected) return;
  window.__grabbyInjected = true;

  let lastPageKey = "";
  let scanTimer = null;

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

    #grabby-btn.error {
      background: rgba(255, 60, 80, 0.95) !important;
      opacity: 1;
      pointer-events: all;
    }
  `;
  (document.head || document.documentElement).appendChild(style);

  // YouTube is an SPA, so watch DOM churn and History API navigation.
  window.addEventListener("yt-navigate-finish", scheduleScan);
  window.addEventListener("popstate", scheduleScan);

  const observer = new MutationObserver(scheduleScan);
  startWhenBodyIsReady();

  function startWhenBodyIsReady() {
    if (document.body) {
      observer.observe(document.body, { subtree: true, childList: true });
      scheduleScan();
      return;
    }

    requestAnimationFrame(startWhenBodyIsReady);
  }

  function scheduleScan() {
    if (scanTimer) return;
    scanTimer = setTimeout(() => {
      scanTimer = null;
      scanForPlayer();
    }, 150);
  }

  // ── Inject button onto the active YouTube player ───────────────────────────

  function scanForPlayer() {
    const videoURL = getCanonicalVideoURL();
    const existing = document.getElementById("grabby-btn");

    if (!videoURL) {
      existing?.remove();
      lastPageKey = "";
      return;
    }

    const player = findPlayerContainer();
    if (!player) return;

    const pageKey = `${videoURL}|${playerSelectorKey(player)}`;
    if (existing && lastPageKey === pageKey && existing.parentElement === player) {
      return;
    }

    existing?.remove();
    injectButton(player, videoURL);
    lastPageKey = pageKey;
  }

  function injectButton(player, videoURL) {
    // Ensure the player is a positioning context
    const pos = getComputedStyle(player).position;
    if (pos === "static") {
      player.style.position = "relative";
    }

    const btn = document.createElement("button");
    btn.id = "grabby-btn";
    btn.textContent = "Download";
    btn.title = "Download with grabby";
    btn.dataset.grabbyUrl = videoURL;

    // Show on player hover, hide when cursor leaves
    player.addEventListener("mouseenter", () => {
      if (!btn.classList.contains("success") && !btn.classList.contains("error")) {
        btn.classList.add("visible");
      }
    });
    player.addEventListener("mouseleave", () => {
      btn.classList.remove("visible");
    });

    btn.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      triggerDownload(btn);
    });

    player.appendChild(btn);
  }

  function triggerDownload(btn) {
    const url = btn.dataset.grabbyUrl || getCanonicalVideoURL();
    if (!url) return;

    btn.textContent = "Sending...";
    btn.classList.add("visible", "success");
    btn.classList.remove("error");

    chrome.runtime.sendMessage(
      {
        type: "grabby_youtube_download",
        url,
        headers: {
          "User-Agent": navigator.userAgent,
          Referer: url,
        },
      },
      (response) => {
        if (chrome.runtime.lastError || !response?.ok) {
          btn.textContent = "grabby not running";
          btn.classList.remove("success");
          btn.classList.add("error");
        } else {
          btn.textContent = "Downloading!";
        }

        setTimeout(() => {
          btn.textContent = "Download";
          btn.classList.remove("success", "error");
        }, 3000);
      },
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  function getCanonicalVideoURL() {
    if (location.pathname === "/watch") {
      const id = new URLSearchParams(location.search).get("v");
      if (isValidVideoID(id)) {
        return `https://www.youtube.com/watch?v=${id}`;
      }
    }

    const shortsMatch = location.pathname.match(/^\/shorts\/([^/?#]+)/);
    if (shortsMatch && isValidVideoID(shortsMatch[1])) {
      return `https://www.youtube.com/shorts/${shortsMatch[1]}`;
    }

    return "";
  }

  function findPlayerContainer() {
    if (location.pathname.startsWith("/shorts/")) {
      const shortsPlayer = document.querySelector(
        "ytd-shorts ytd-player, ytd-reel-video-renderer[is-active] #player-container, ytd-reel-video-renderer[is-active] #movie_player",
      );
      if (shortsPlayer) return shortsPlayer;
    }

    return document.querySelector("#movie_player, #player-container");
  }

  function isValidVideoID(id) {
    return typeof id === "string" && /^[A-Za-z0-9_-]{6,}$/.test(id);
  }

  function playerSelectorKey(player) {
    if (player.id) return `#${player.id}`;
    return player.tagName.toLowerCase();
  }
})();
