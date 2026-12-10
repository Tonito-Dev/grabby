import 'package:flutter/services.dart';

import '../core/platform.dart';

/// The phone's media volume (Android), so the player's volume gesture can
/// make sound louder, not only quieter than the system level.
class SystemVolume {
  SystemVolume._();

  static const _channel = MethodChannel('grabby/files');

  static bool get supported => Platforms.isAndroid;

  /// Current media volume from 0 to 1, or null where unsupported.
  static Future<double?> get() => _call('getVolume');

  /// Sets the media volume (0 to 1) and returns what the phone settled on.
  static Future<double?> set(double value) => _call('setVolume', {'value': value.clamp(0.0, 1.0)});

  static Future<double?> _call(String method, [Map<String, Object?>? args]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<double>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
