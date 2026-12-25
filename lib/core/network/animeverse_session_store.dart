import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'animeverse_client.dart';
import 'animeverse_crypto.dart';
import 'animeverse_vault.dart';

/// Persists the AnimeLovers encrypted session (X25519 keys, session ID and
/// derived passphrase) encrypted at rest across app launches.
class SharedPreferencesSessionStore implements SessionStore {
  SharedPreferencesSessionStore(this._prefs);

  static const String storageKey = 'animeverse_enc_session_v3';

  final SharedPreferences _prefs;

  @override
  Future<Map<String, dynamic>?> read() async {
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final plain = await AnimeVerseCrypto.decryptSalted(
        raw,
        AnimeVerseVault.sessionStoragePassphrase,
      );
      final decoded = jsonDecode(plain);
      if (decoded is Map) {
        return decoded.map(
          (key, value) => MapEntry(key.toString(), value),
        );
      }
    } catch (_) {
      // Legacy plaintext or corrupt entry — treat as missing to re-handshake.
    }
    return null;
  }

  @override
  Future<void> write(Map<String, dynamic> data) async {
    final encrypted = await AnimeVerseCrypto.encryptSalted(
      jsonEncode(data),
      AnimeVerseVault.sessionStoragePassphrase,
    );
    await _prefs.setString(storageKey, encrypted);
  }

  @override
  Future<void> clear() async {
    await _prefs.remove(storageKey);
  }
}
