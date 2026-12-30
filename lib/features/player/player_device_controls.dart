import 'package:flutter/services.dart';

/// Platform bridge to control Android screen brightness, media volume, and
/// wake-lock (`FLAG_KEEP_SCREEN_ON`) without showing overlapping system popups.
///
/// Fails softly on platforms/tests where the native handler is not registered.
class PlayerDeviceControls {
  PlayerDeviceControls._();

  static const MethodChannel _channel =
      MethodChannel('com.anistream.anistream_app/player_controls');

  /// Returns current brightness ratio in `[0.0, 1.0]`.
  static Future<double> getBrightness() async {
    try {
      final result = await _channel.invokeMethod<double>('getBrightness');
      return (result ?? 0.5).clamp(0.0, 1.0);
    } on MissingPluginException {
      return 0.5;
    } on PlatformException {
      return 0.5;
    }
  }

  /// Sets window brightness override in `[0.01, 1.0]`.
  static Future<void> setBrightness(double value) async {
    try {
      await _channel.invokeMethod<void>(
        'setBrightness',
        <String, dynamic>{'value': value.clamp(0.01, 1.0)},
      );
    } on MissingPluginException {
      // No-op outside Android runtime.
    } on PlatformException {
      // Ignore platform failures softly.
    }
  }

  /// Clears window brightness override so the device uses system brightness.
  static Future<void> resetBrightness() async {
    try {
      await _channel.invokeMethod<void>('resetBrightness');
    } on MissingPluginException {
      // No-op outside Android runtime.
    } on PlatformException {
      // Ignore platform failures softly.
    }
  }

  /// Returns current media stream volume ratio in `[0.0, 1.0]`.
  static Future<double> getVolume() async {
    try {
      final result = await _channel.invokeMethod<double>('getVolume');
      return (result ?? 0.5).clamp(0.0, 1.0);
    } on MissingPluginException {
      return 0.5;
    } on PlatformException {
      return 0.5;
    }
  }

  /// Sets media stream volume ratio in `[0.0, 1.0]` silently (no system UI).
  static Future<void> setVolume(double value) async {
    try {
      await _channel.invokeMethod<void>(
        'setVolume',
        <String, dynamic>{'value': value.clamp(0.0, 1.0)},
      );
    } on MissingPluginException {
      // No-op outside Android runtime.
    } on PlatformException {
      // Ignore platform failures softly.
    }
  }

  /// Enables or disables keeping the screen awake during playback.
  static Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod<void>(
        'setKeepScreenOn',
        <String, dynamic>{'enabled': enabled},
      );
    } on MissingPluginException {
      // No-op outside Android runtime.
    } on PlatformException {
      // Ignore platform failures softly.
    }
  }

  /// Returns `true` when the device has a validated internet connection.
  /// Defaults to `true` outside Android runtime so tests stay online.
  static Future<bool> isOnline() async {
    try {
      final result = await _channel.invokeMethod<bool>('isOnline');
      return result ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// Returns `true` when the active network transport is Wi-Fi.
  /// Defaults to `true` outside Android runtime.
  static Future<bool> isWifi() async {
    try {
      final result = await _channel.invokeMethod<bool>('isWifi');
      return result ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }
}
