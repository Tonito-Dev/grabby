// popup.js

const statusDot = document.getElementById("statusDot");
const statusText = document.getElementById("statusText");
const urlInput = document.getElementById("urlInput");
const addBtn = document.getElementById("addBtn");
const feedback = document.getElementById("feedback");

// ── Check if grabby server is reachable ─────────────────────────────────────────

async function checkServer() {
  try {
    const res = await fetch("http://localhost:9614/ping", {
      cache: "no-store",
    });
    if (res.ok) {
      statusDot.classList.add("connected");
      statusDot.classList.remove("disconnected");
      statusText.textContent = "Connected to grabby";
      return true;
    }
  } catch (_) {}
  statusDot.classList.add("disconnected");
  statusDot.classList.remove("connected");
  statusText.textContent = "grabby not running — start it in your terminal";
  return false;
}

checkServer();

// ── Add URL manually ──────────────────────────────────────────────────────────

addBtn.addEventListener("click", async () => {
  const url = urlInput.value.trim();
  if (!url) {
    showFeedback("Please enter a URL", "error");
    return;
  }

  const alive = await checkServer();
  if (!alive) {
    showFeedback("grabby is not running!", "error");
    return;
  }

  // Send to background script which has the WebSocket open
  chrome.runtime.sendMessage({ type: "grabby_manual_add", url }, (response) => {
    if (response && response.ok) {
      showFeedback("✓ Added to grabby!", "ok");
      urlInput.value = "";
    } else {
      showFeedback("Failed to send to grabby", "error");
    }
  });
});

urlInput.addEventListener("keydown", (e) => {
  if (e.key === "Enter") addBtn.click();
});

function showFeedback(msg, type) {
  feedback.textContent = msg;
  feedback.style.color = type === "error" ? "#ff4466" : "#00ff88";
  setTimeout(() => {
    feedback.textContent = "";
  }, 3000);
}
