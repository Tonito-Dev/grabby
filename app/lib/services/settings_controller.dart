import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show Color, ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/platform.dart';

/// User preferences, persisted with shared_preferences.
class SettingsController extends ChangeNotifier {
  SettingsController._(this._prefs);

  final SharedPreferencesWithCache _prefs;

  static Future<SettingsController> load() async {
    final prefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    );
    return SettingsController._(prefs);
  }

  ThemeMode get themeMode => ThemeMode.values.firstWhere(
        (m) => m.name == _prefs.getString('themeMode'),
        orElse: () => ThemeMode.system,
      );
  set themeMode(ThemeMode v) => _set('themeMode', v.name);

  /// Seed colour for the theme engine (see AccentPalette).
  Color get accentSeed => Color(_prefs.getInt('accentSeed') ?? 0xFF0E9F8A);
  set accentSeed(Color v) => _set('accentSeed', v.toARGB32());

  /// Folder for finished downloads (desktop only).
  String get downloadDir =>
      _prefs.getString('downloadDir') ?? Platforms.defaultDesktopDownloadDir();
  set downloadDir(String v) => _set('downloadDir', v);

  /// How many downloads may run at the same time.
  int get maxConcurrent => _prefs.getInt('maxConcurrent') ?? 3;
  set maxConcurrent(int v) => _set('maxConcurrent', v.clamp(1, 8));

  /// Parallel connections per download when the server supports ranges.
  int get connections => _prefs.getInt('connections') ?? 6;
  set connections(int v) => _set('connections', v.clamp(1, 16));

  /// Sort finished files into Videos, Music, Documents… sub-folders.
  bool get organizeFolders => _prefs.getBool('organizeFolders') ?? true;
  set organizeFolders(bool v) => _set('organizeFolders', v);

  bool get wifiOnly => _prefs.getBool('wifiOnly') ?? false;
  set wifiOnly(bool v) => _set('wifiOnly', v);

  bool get notifications => _prefs.getBool('notifications') ?? true;
  set notifications(bool v) => _set('notifications', v);

  /// Offer to download a link found on the clipboard.
  bool get clipboardWatch => _prefs.getBool('clipboardWatch') ?? true;
  set clipboardWatch(bool v) => _set('clipboardWatch', v);

  bool get launchAtStartup => _prefs.getBool('launchAtStartup') ?? true;
  set launchAtStartup(bool v) => _set('launchAtStartup', v);

  /// Closing the window hides it to the tray instead of quitting.
  bool get minimizeToTray => _prefs.getBool('minimizeToTray') ?? true;
  set minimizeToTray(bool v) => _set('minimizeToTray', v);

  /// Accept downloads from the browser extension on localhost:9614.
  bool get extensionServer => _prefs.getBool('extensionServer') ?? true;
  set extensionServer(bool v) => _set('extensionServer', v);

  bool get onboarded => _prefs.getBool('onboarded') ?? false;
  set onboarded(bool v) => _set('onboarded', v);

  void _set(String key, Object value) {
    switch (value) {
      case final bool b:
        _prefs.setBool(key, b);
      case final int i:
        _prefs.setInt(key, i);
      case final String s:
        _prefs.setString(key, s);
    }
    notifyListeners();
  }
}
