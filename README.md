# grabby
<img width="125" height="125" alt="grabby" src="https://github.com/user-attachments/assets/cb4b0a54-28b4-479f-8538-5a0a4d63ef2b" />

grabby is a download manager and music player. It comes in two parts:

- **The grabby app** (`app/`, Flutter) for Android, iOS, macOS, Windows and Linux. It downloads files, videos and music, plays them back, and streams music with synced lyrics.
- **The desktop app** (Go and Wails, in the repository root), with a browser extension that sends browser downloads to it.

<p align="center">
  <img src="docs/screenshots/lyrics-sync.gif" width="240" alt="Synced lyrics filling in as the song plays and gliding to the next line" />
  <img src="docs/screenshots/lyric-share.gif" width="240" alt="Selecting lyric lines and sharing them as a card, switching looks and shapes" />
</p>
<p align="center"><sub>Lyrics that follow the song, and lines shared as a card. The song in these clips is made up for the demo.</sub></p>

<p align="center">
  <img src="docs/screenshots/downloads-dark.png" width="200" alt="Downloads with live speed and progress" />
  <img src="docs/screenshots/add.png" width="200" alt="New download sheet" />
  <img src="docs/screenshots/library.png" width="200" alt="Library sorted into folders" />
</p>
<p align="center">
  <img src="docs/screenshots/lyrics.png" width="200" alt="Synced lyrics that follow the song" />
  <img src="docs/screenshots/lyric-card.png" width="200" alt="Lyric card ready to share" />
</p>

## The grabby app

### Downloads

- Paste a link or copy one: grabby notices copied links and offers to download them.
- Splits large files into parallel connections for speed, and lets you pause, resume, retry and cancel downloads.
- Shows live speed, time left and overall progress, in the app and in notifications.
- Keeps downloading in the background on Android and iOS.
- Sorts finished files into Video, Music, Documents, Images, Compressed, Programs and General.
- Lets you set the number of simultaneous downloads, the connections per file and a Wi-Fi only mode.

### Video and music from links

- **YouTube:** offers every quality from 144p to 4K, plus audio only (AAC or Opus at several bitrates).
  - On Android, HD video and its sound are downloaded separately and merged on the phone, without re-encoding.
- **YouTube playlists:** paste a playlist link to see every song, then play, shuffle or download the whole list as audio or as video (1080p, 720p or 360p).
- **Instagram:** downloads public posts, reels and carousels without signing in. Sign in to download from accounts you follow.
- **Other sites:** works with most video sites and direct file links.

### Discover: music from YouTube

- Search songs, artists and playlists, with album art and clean titles.
- Tapping a song starts a radio. The songs that follow are picked by YouTube's recommendations and more load as you listen.
- **Mini player and background playback:** music keeps playing while you browse, with controls on the lock screen and in notifications.
- **Now Playing:** shuffle, repeat, queue, playback speed and a sleep timer.
- **One-tap song download:** the download button shows progress as a ring and a tick when the song is done. Choose "Download video or other quality" for any other format.
- **Offline playback:** songs you have downloaded play from your phone instead of streaming.
- **Failed songs are skipped:** if a song can't play, grabby moves on to the next one.

### Lyrics

- Synced lyrics that follow the song, Apple Music style. The sung part fills in word by word, other lines blur with distance, and the view opens at the line being sung.
- Tap a line to jump to that part of the song.
- **Sources:** LRCLIB and NetEase for synced lyrics, with YouTube Music and lyrics.ovh as plain-text fallbacks.
- Long-press lines to select them, then copy or share them as text.
- **Lyric cards:** turn selected lines into an image for a WhatsApp status or chat.
  - Status (9:16) or square shape.
  - The song's blurred cover or one of five colour gradients.
  - The lines around your quote can be shown faded, so it keeps its place in the song.
- **Lyric videos (Android):** share selected lines as a video of up to 30 seconds. The lyrics scroll and fill in as they are sung, over the card's background, with that part of the song as the sound.
- **Saved for offline:** lyrics are saved when a song plays and when it is downloaded. Downloaded songs keep their lyrics for good; lyrics of songs you only played are kept for the 400 most recent.

### Viewing and playback

- Built-in video, music and photo viewer, with gestures for volume and seeking. The screen stays on while a video plays.
- Share any download to other apps, or open it in another app.

### Look and feel

- Light, dark or automatic theme, with a choice of accent colours.

### Platforms

| | Android | iOS | macOS | Windows / Linux |
|---|---|---|---|---|
| Downloads, library, viewer | Yes | Yes | Yes | Yes |
| Discover, music player, lyrics | Yes | Yes | Yes | No |
| HD YouTube video (merged on device) | Yes | No (up to 360p with sound) | No (up to 360p with sound) | No |

### Build and run

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install) with Dart 3.14 or later.

```sh
cd app
flutter pub get
flutter run                     # on a connected phone or the desktop
flutter build apk --release     # Android APK in build/app/outputs/flutter-apk/
```

Tests:

```sh
cd app
flutter test                                 # widget tests
flutter test tool/music_extras_live_test.dart  # live lyrics, search and playlist checks (needs internet)
flutter test tool/readme_animations_test.dart  # re-renders the GIFs in this README
```

### A note on YouTube

grabby streams and downloads from YouTube using the same public interfaces the official apps use. This is against YouTube's terms of service, and YouTube changes these interfaces often, so these features can stop working until grabby is updated. Only download content you have the right to download.

## The desktop app (Go and Wails)

The desktop app has a React interface for queuing downloads, following their progress, pausing or resuming them and reviewing download history. A companion browser extension sends browser downloads to the app running on your computer.

### Features

- Downloads regular files with parallel HTTP range requests when the server supports them, and a single connection when it doesn't.
- Add URLs in the app, or send downloads from the browser extension.
- Pause, resume and cancel downloads, with live progress and speed.
- Download YouTube videos through `yt-dlp`, with format selection in the app.
- Completed downloads are saved to `~/Downloads` by default, and download history is kept locally.

### Requirements

- Go 1.26.3 or later
- Node.js and npm
- The Wails v2 CLI and the native build dependencies for your operating system. See the [Wails installation guide](https://wails.io/docs/gettingstarted/installation/) for platform-specific requirements.
- `yt-dlp` and `ffmpeg` are needed only for YouTube downloads.

Install the Wails CLI:

```sh
go install github.com/wailsapp/wails/v2/cmd/wails@v2.12.0
```

### Build and run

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

### Use the browser extension

1. Start grabby so its local extension server is available at `ws://localhost:9614/ws`.
2. In Chrome or another Chromium-based browser, open `chrome://extensions`.
3. Enable **Developer mode**, choose **Load unpacked**, and select this repository's `extension/` directory.
4. Approve the requested browser permissions. When grabby is running, browser downloads can be handed off to the app.

The extension also adds a download action to YouTube pages. Keep grabby open while initiating browser downloads so the extension can connect to its local server.

### YouTube downloads

Install the required command-line tools:

```sh
python3 -m pip install yt-dlp
```

Install `ffmpeg` using your operating system's package manager. grabby invokes `yt-dlp` for YouTube URLs and uses `ffmpeg` to merge audio and video when needed.

### Data locations

- Downloaded files: `~/Downloads`
- Download history: `~/.local/share/grabby/history.db`
- Browser extension connection: `ws://localhost:9614/ws`

On Linux, grabby also configures itself to start at login. Remove `~/.config/autostart/grabby.desktop` to disable that behavior.

## Project layout

```text
app/                  The grabby app (Flutter): Android, iOS, macOS, Windows, Linux
docs/screenshots/     Screenshots used in this README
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
