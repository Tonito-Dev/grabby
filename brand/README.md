# grabby brand kit

Transparent PNGs of the grabby mark (the fast "G" with a download badge),
rendered from the same vector painter the app uses
(`app/lib/ui/widgets/brand.dart`). The gap around the download badge is cut
out, so every file sits cleanly on any background.

| File | Use on |
| --- | --- |
| `grabby-mark.png`, `grabby-logo.png` | light backgrounds (teal G, dark badge) |
| `grabby-mark-on-dark.png`, `grabby-logo-on-dark.png` | dark backgrounds (mint G, white badge) |
| `grabby-mark-teal.png`, `grabby-logo-teal.png` | any background, one colour |
| `grabby-mark-white.png`, `grabby-logo-white.png` | photos and coloured backgrounds |
| `grabby-mark-black.png`, `grabby-logo-black.png` | print, light photos |

`grabby-mark-*` is the symbol alone (1024 × 1024); `grabby-logo-*` adds the
wordmark, set in Geist SemiBold.

To regenerate these files and the app icons:

```bash
cd app
flutter test tool/render_icons_test.dart
dart run flutter_launcher_icons
```
