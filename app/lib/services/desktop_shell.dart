import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../core/format.dart';
import 'download_manager.dart';
import 'settings_controller.dart';

/// Desktop integration: tray icon, hide-to-tray, start at login.
///
/// While the window is hidden Flutter stops producing frames, so a hidden
/// grabby costs only what the transfers themselves cost.
class DesktopShell {
  DesktopShell({required this.manager, required this.settings});

  final DownloadManager manager;
  final SettingsController settings;

  /// Called when the tray menu asks for a new download.
  VoidCallback? onNewDownload;

  Window? _window;
  TrayIcon? _tray;
  // Held so the native menu is not finalized while the tray shows it.
  // ignore: unused_field
  Menu? _menu;
  String _lastTooltip = '';
  bool _quitting = false;

  Future<void> init({required bool startHidden}) async {
    final window = WindowManager.instance.getCurrent();
    _window = window;
    if (window != null) {
      window.title = 'grabby';
      // Developer preview of the phone layout:
      //   flutter run -d macos --dart-define=PHONE_PREVIEW=true
      const phonePreview = bool.fromEnvironment('PHONE_PREVIEW');
      window.minimumSize = (phonePreview ? const Size(360, 640) : const Size(420, 640)).toNative();
      if (startHidden) {
        window.hide();
      } else {
        window.setSize((phonePreview ? const Size(412, 880) : const Size(1180, 800)).toNative(), false);
        window.center();
        window.show();
      }
      window.addListener((event) {
        if (event is WindowCloseRequestedEvent && !_quitting && settings.minimizeToTray) {
          event.request.cancel();
          window.hide();
        }
      });
    }

    await _initTray();
    manager.stats.addListener(_updateTooltip);
    settings.addListener(_syncAutostart);
    await _syncAutostart();
  }

  void show() {
    final w = _window;
    if (w == null) return;
    if (w.isMinimized) w.restore();
    w.show();
    w.focus();
  }

  Future<void> quit() async {
    _quitting = true;
    await manager.shutdown();
    _tray?.dispose();
    exit(0);
  }

  // ── Tray ──────────────────────────────────────────────────────────────

  Future<void> _initTray() async {
    try {
      final tray = TrayIcon.create();
      final menu = Menu.create();
      if (tray == null || menu == null) return;
      tray.icon = ImageAsset.fromAsset(
          Platform.isWindows ? 'assets/images/tray.ico' : 'assets/images/tray.png');
      tray.setTooltip('grabby');

      void item(String label, VoidCallback onClick) {
        final mi = MenuItem.createWithLabelAndType(label, MenuItemType.normal);
        if (mi == null) return;
        mi.addListener((event) {
          if (event is MenuItemClickedEvent) onClick();
        });
        menu.addItem(mi);
      }

      item('Open grabby', show);
      item('New download…', () {
        show();
        onNewDownload?.call();
      });
      menu.addSeparator();
      item('Pause all', manager.pauseAll);
      item('Resume all', manager.resumeAll);
      menu.addSeparator();
      item('Quit grabby', quit);

      tray.setContextMenu(menu);
      tray.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
      tray.addListener((event) {
        if (event is TrayIconClickedEvent || event is TrayIconDoubleClickedEvent) show();
      });
      tray.setVisible(true);
      _tray = tray;
      _menu = menu;
    } catch (e) {
      debugPrint('Tray unavailable: $e');
    }
  }

  void _updateTooltip() {
    final s = manager.stats.value;
    final text = s.active == 0
        ? 'grabby'
        : 'grabby — ${s.active} downloading${s.speed > 0 ? ' · ${formatSpeed(s.speed)}' : ''}';
    if (text == _lastTooltip) return;
    _lastTooltip = text;
    _tray?.setTooltip(text);
  }

  // ── Start at login ────────────────────────────────────────────────────

  bool? _autostartApplied;

  Future<void> _syncAutostart() async {
    final want = settings.launchAtStartup;
    if (_autostartApplied == want) return;
    _autostartApplied = want;
    try {
      await setAutostart(want);
    } catch (e) {
      debugPrint('Autostart update failed: $e');
    }
  }

  static Future<void> setAutostart(bool enabled) async {
    final exe = Platform.resolvedExecutable;
    final home = Platform.environment['HOME'] ?? '';
    if (Platform.isLinux) {
      final file = File('$home/.config/autostart/grabby.desktop');
      if (!enabled) {
        if (await file.exists()) await file.delete();
        return;
      }
      await file.parent.create(recursive: true);
      await file.writeAsString('''
[Desktop Entry]
Type=Application
Name=grabby
Comment=Download manager running in the background
Exec="$exe" --hidden
Icon=grabby
Terminal=false
Categories=Network;FileTransfer;
X-GNOME-Autostart-enabled=true
''');
    } else if (Platform.isMacOS) {
      final file = File('$home/Library/LaunchAgents/tech.depriver.grabby.plist');
      if (!enabled) {
        if (await file.exists()) await file.delete();
        return;
      }
      await file.parent.create(recursive: true);
      await file.writeAsString('''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>tech.depriver.grabby</string>
  <key>ProgramArguments</key>
  <array><string>$exe</string><string>--hidden</string></array>
  <key>RunAtLoad</key><true/>
</dict>
</plist>
''');
    } else if (Platform.isWindows) {
      const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
      if (enabled) {
        await Process.run('reg', ['add', key, '/v', 'grabby', '/t', 'REG_SZ', '/d', '"$exe" --hidden', '/f']);
      } else {
        await Process.run('reg', ['delete', key, '/v', 'grabby', '/f']);
      }
    }
  }
}
