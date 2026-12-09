import 'dart:io';

import 'package:flutter/foundation.dart';

/// Small platform helpers. Everything here is a cheap getter.
abstract final class Platforms {
  static bool get isDesktop =>
      !kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows);
  static bool get isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  static bool get isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get isIOS => !kIsWeb && Platform.isIOS;
  static bool get isApple => !kIsWeb && (Platform.isIOS || Platform.isMacOS);

  /// Default folder for finished downloads on desktop.
  static String defaultDesktopDownloadDir() {
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    final sep = Platform.pathSeparator;
    return '$home${sep}Downloads${sep}Grabby';
  }
}
