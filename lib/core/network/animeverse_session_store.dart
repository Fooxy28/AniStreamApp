import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'animeverse_client.dart';

/// Persists the AnimeLovers encrypted session (X25519 keys, session ID and
/// derived passphrase) across app launches.
class SharedPreferencesSessionStore implements SessionStore {
  SharedPreferencesSessionStore(this._prefs);

  static const String storageKey = 'animeverse_enc_session_v3';

  final SharedPreferences _prefs;

  @override
  Future<Map<String, dynamic>?> read() async {
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map(
          (key, value) => MapEntry(key.toString(), value),
        );
      }
    } catch (_) {
      // Corrupt entry — treat as missing.
    }
    return null;
  }

  @override
  Future<void> write(Map<String, dynamic> data) async {
    await _prefs.setString(storageKey, jsonEncode(data));
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(storageKey);
  }
}
