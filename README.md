# grabby — Go Download Manager

A Linux download manager built with Go + Bubble Tea, inspired by IDM.
Intercepts browser downloads via a Chrome/Firefox extension and downloads
files using parallel chunked HTTP connections.

---

## Features

- **Parallel chunked downloads** — splits files into 8 concurrent byte-range requests
- **Browser extension** — auto-intercepts downloads from Chrome/Chromium/Firefox
- **YouTube support** — one-click download button on YouTube pages (via yt-dlp)
- **Pause / Resume / Cancel** — full download lifecycle control
- **Beautiful TUI** — Bubble Tea terminal UI with live progress bars and speed
- **WebSocket server** — extension communicates via `ws://localhost:9614/ws`

---

## Requirements

```bash
# Go 1.21+
go version

# yt-dlp (for YouTube downloads)
pip install yt-dlp

# ffmpeg (for merging YouTube video+audio)
sudo apt install ffmpeg
```

---

## Build & Run

```bash
# Clone and enter the project
cd grabby

# Download dependencies
go mod tidy

# Build
go build -o grabby ./cmd/main.go

# Run
./grabby
```

The TUI starts and the WebSocket server listens on `localhost:9614`.

---

## Install the Browser Extension

### Chrome / Chromium / Brave

1. Open `chrome://extensions`
2. Enable **Developer mode** (top right)
3. Click **Load unpacked**
4. Select the `extension/` folder in this project

### Firefox

1. Open `about:debugging#/runtime/this-firefox`
2. Click **Load Temporary Add-on**
3. Select `extension/manifest.json`

---

## TUI Keybindings

| Key       | Action                     |
|-----------|----------------------------|
| `a`       | Add a URL manually         |
| `j / ↓`   | Move selection down        |
| `k / ↑`   | Move selection up          |
| `p`       | Pause selected download    |
| `r`       | Resume paused download     |
| `c / x`   | Cancel selected download   |
| `?`       | Toggle help screen         |
| `q`       | Quit                       |

---

## Project Structure

```
grabby/
├── cmd/
│   └── main.go                  # Entry point
├── internal/
│   ├── server/
│   │   └── server.go            # WebSocket server (port 9614)
│   ├── downloader/
│   │   ├── downloader.go        # Chunked parallel HTTP engine
│   │   └── youtube.go           # yt-dlp integration
│   ├── queue/
│   │   └── queue.go             # Download queue + event bus
│   └── tui/
│       ├── model.go             # Bubble Tea model + types
│       ├── update.go            # Bubble Tea update (keyboard / events)
│       └── view.go              # Bubble Tea view (rendering)
├── extension/
│   ├── manifest.json            # Chrome extension manifest v3
│   ├── background.js            # Service worker — intercepts downloads
│   ├── content_youtube.js       # Injected into YouTube pages
│   ├── popup.html               # Extension popup UI
│   └── popup.js                 # Popup logic
├── go.mod
└── README.md
```

---

## How It Works

```
Browser visits a page with a downloadable file
          │
          ▼
Extension (background.js) monitors all HTTP responses
          │
          ├─ Sees Content-Disposition: attachment  ──┐
          ├─ Sees application/octet-stream MIME type ─┤  Cancel browser download
          ├─ Sees .zip / .mp4 / .exe extension ──────┘  Send URL to grabby via WebSocket
          │
          ▼
grabby server (localhost:9614) receives the request
          │
          ▼
Queue adds the download → goroutine starts
          │
          ├─ YouTube URL? → shell out to yt-dlp
          │
          └─ Regular URL?
               HEAD request → check Content-Length + Accept-Ranges
               │
               ├─ Range supported → 8 parallel goroutines with Range: bytes=X-Y
               │                    merge chunks into final file
               │
               └─ No range support → single connection stream
          │
          ▼
Bubble Tea TUI receives progress events via channel
Progress bars update in real time
```

---

## Configuration

Edit `cmd/main.go` to change:
- `outputDir` — where files are saved (default: `~/Downloads`)
- Number of chunks — set `dl.Chunks` in `queue.go` (default: 8)
- Server port — change `:9614` in `main.go` and `extension/background.js`

---

## Dependencies

| Package | Purpose |
|---|---|
| `github.com/charmbracelet/bubbletea` | TUI framework |
| `github.com/charmbracelet/bubbles` | Progress bars, text input |
| `github.com/charmbracelet/lipgloss` | Terminal styling |
| `github.com/gorilla/websocket` | WebSocket server |
| `github.com/google/uuid` | Download IDs |
