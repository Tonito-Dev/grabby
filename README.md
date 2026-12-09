# grabby
<img width="1254" height="1254" alt="grabby" src="https://github.com/user-attachments/assets/cb4b0a54-28b4-479f-8538-5a0a4d63ef2b" />

grabby is a desktop download manager built with Go and Wails. Its React interface lets you queue downloads, monitor progress, pause or resume them, and review download history. A companion browser extension can send browser downloads to the app running on your computer.

## Features

- Download regular files with parallel HTTP range requests when the server supports them; otherwise use a single connection.
- Add URLs from the app or send downloads from the browser extension.
- Pause, resume, and cancel downloads, with live progress and speed.
- Download YouTube videos through `yt-dlp`, with format selection in the app.
- Save completed downloads to `~/Downloads` by default and keep local download history.

## Requirements

- Go 1.26.3 or later
- Node.js and npm
- The Wails v2 CLI and the native build dependencies for your operating system. See the [Wails installation guide](https://wails.io/docs/gettingstarted/installation/) for platform-specific requirements.
- `yt-dlp` and `ffmpeg` are needed only for YouTube downloads.

Install the Wails CLI:

```sh
go install github.com/wailsapp/wails/v2/cmd/wails@v2.12.0
```

## Build and run

From the repository root:

```sh
wails doctor
wails build
```

The desktop application is written to `build/bin/`. Run it with:

```sh
./build/bin/grabby
```

For frontend/backend development with the Wails development server:

```sh
wails dev
```

## Use the browser extension

1. Start grabby so its local extension server is available at `ws://localhost:9614/ws`.
2. In Chrome or another Chromium-based browser, open `chrome://extensions`.
3. Enable **Developer mode**, choose **Load unpacked**, and select this repository's `extension/` directory.
4. Approve the requested browser permissions. When grabby is running, browser downloads can be handed off to the app.

The extension also adds a download action to YouTube pages. Keep grabby open while initiating browser downloads so the extension can connect to its local server.

## YouTube downloads

Install the required command-line tools:

```sh
python3 -m pip install yt-dlp
```

Install `ffmpeg` using your operating system's package manager. grabby invokes `yt-dlp` for YouTube URLs and uses `ffmpeg` to merge audio and video when needed.

## Data locations

- Downloaded files: `~/Downloads`
- Download history: `~/.local/share/grabby/history.db`
- Browser extension connection: `ws://localhost:9614/ws`

On Linux, grabby also configures itself to start at login. Remove `~/.config/autostart/grabby.desktop` to disable that behavior.

## Project layout

```text
app.go, main.go       Wails application and Go entry point
internal/downloader   HTTP and YouTube download logic
internal/history      Local download-history database
internal/queue        Download queue and lifecycle
internal/server       Local WebSocket server for the extension
frontend/             React and TypeScript user interface
extension/            Browser extension
build/                Wails platform build assets and output
```

## License

This repository does not currently include a license. Making it public does not by itself grant permission to reuse, modify, or redistribute the code.
