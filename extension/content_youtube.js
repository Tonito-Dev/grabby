// content_youtube.js — injected into YouTube pages
// Detects when the user is watching a video and shows the grabby download button.

(function () {
  "use strict";

  // Avoid double-injection
  if (window.__grabbyInjected) return;
  window.__grabbyInjected = true;

  let lastURL = "";
  let buttonInjected = false;

  // ── Observe URL changes (YouTube is a SPA) ──────────────────────────────────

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
    // Wait for YouTube's player controls to render, then inject button
    waitForElement("#above-the-fold", 8000).then(injectButton).catch(() => {});
  }

  // ── Inject the Download button ──────────────────────────────────────────────

  function injectButton() {
    if (buttonInjected) return;
    if (document.getElementById("grabby-btn")) return;

    const container = document.querySelector("#above-the-fold #top-row") ||
                      document.querySelector("#above-the-fold");
    if (!container) return;

    const btn = document.createElement("button");
    btn.id = "grabby-btn";
    btn.textContent = "⬇ Download";
    btn.title = "Download with grabby";
    Object.assign(btn.style, {
      marginLeft: "12px",
      padding: "8px 16px",
      background: "#7B61FF",
      color: "#fff",
      border: "none",
      borderRadius: "20px",
      fontWeight: "bold",
      fontSize: "14px",
      cursor: "pointer",
      verticalAlign: "middle",
      zIndex: "9999",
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
      btn.style.background = "#00aa55";
      setTimeout(() => {
        btn.textContent = "⬇ Download";
        btn.style.background = "#7B61FF";
      }, 3000);
    });

    container.appendChild(btn);
    buttonInjected = true;
  }

  // ── Helpers ─────────────────────────────────────────────────────────────────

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
