import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform bridge to the Android foreground download service.
///
/// Fails softly on non-Android platforms and tests where no native channel is
/// registered.
class BackgroundDownloadBridge {
  BackgroundDownloadBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.anistream.anistream_app/background_download');
  static const EventChannel _eventsChannel =
      EventChannel('com.anistream.anistream_app/background_download_events');

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  static Future<void> requestNotificationPermission() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('requestNotificationPermission');
    } on MissingPluginException {
      // No-op outside Android runtime.
    } on PlatformException {
      // Ignore permission prompt failures softly.
    }
  }

  static Future<bool> enqueueTask({
    required String episodeId,
    required String animeTitle,
    required String episodeLabel,
    required String resolution,
    required String localFilePath,
    required List<String> urls,
    required String userAgent,
  }) async {
    if (!isSupported) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        'enqueueTask',
        <String, dynamic>{
          'episodeId': episodeId,
          'animeTitle': animeTitle,
          'episodeLabel': episodeLabel,
          'resolution': resolution,
          'localFilePath': localFilePath,
          'urls': urls,
          'userAgent': userAgent,
        },
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> cancelTask(String episodeId) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>(
        'cancelTask',
        <String, dynamic>{'episodeId': episodeId},
      );
    } on MissingPluginException {
      // No-op outside Android runtime.
    } on PlatformException {
      // Ignore platform failures softly.
    }
  }

  static Future<void> cancelAll() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('cancelAll');
    } on MissingPluginException {
      // No-op outside Android runtime.
    } on PlatformException {
      // Ignore platform failures softly.
    }
  }

  /// Returns `null` when the native channel is unavailable (e.g. tests or
  /// non-Android platforms).
  static Future<List<Map<String, dynamic>>?> getTasks() async {
    if (!isSupported) return null;
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getTasks');
      if (raw == null) return const <Map<String, dynamic>>[];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (e) => e.map((k, v) => MapEntry(k.toString(), v)),
          )
          .toList(growable: false);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Stream<Map<String, dynamic>> events() {
    if (!isSupported) {
      return const Stream<Map<String, dynamic>>.empty();
    }
    return _eventsChannel.receiveBroadcastStream().where((e) => e is Map).map(
      (e) {
        final map = e as Map<dynamic, dynamic>;
        return map.map((k, v) => MapEntry(k.toString(), v));
      },
    );
  }
}
