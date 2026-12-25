import 'dart:convert';

import 'package:anistream_app/core/network/animeverse_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('AnimeVerseCrypto', () {
    test('EVP_BytesToKey MD5 matches OpenSSL for a fixed salt', () {
      final derived = AnimeVerseCrypto.evpBytesToKey(
        utf8.encode('password'),
        <int>[1, 2, 3, 4, 5, 6, 7, 8],
      );
      expect(
        _hex(derived),
        'e7b0971e52ca5cc8d0539fb3412f6316f7ba2e6ee293d9f3457b99436b51ce02'
        '8d450e2ed75a84a923d4eac9fe49226b',
      );
    });

    test('decryptSalted decrypts an OpenSSL-compatible ciphertext', () async {
      const ciphertext =
          'U2FsdGVkX18BAgMEBQYHCP5zKVAp8jMcO4kLH5YU7YOfSiWRLg2z0kehoWg8dkQ4';
      final plain = await AnimeVerseCrypto.decryptSalted(
        ciphertext,
        'testpass',
      );
      expect(plain, '{"hello":"world"}');
    });

    test('encryptSalted/decryptSalted round-trips and uses Salted__ prefix',
        () async {
      final encrypted = await AnimeVerseCrypto.encryptSalted(
        '{"pesan":"halo dunia"}',
        'passphrase-uji',
      );
      final raw = base64.decode(encrypted);
      expect(String.fromCharCodes(raw.sublist(0, 8)), 'Salted__');
      expect(raw.length, greaterThan(16));
      final decrypted = await AnimeVerseCrypto.decryptSalted(
        encrypted,
        'passphrase-uji',
      );
      expect(decrypted, '{"pesan":"halo dunia"}');
      expect(
        () => AnimeVerseCrypto.decryptSalted(encrypted, 'salah'),
        throwsA(anything),
      );
    });

    test('X25519 + HKDF-SHA256 matches RFC 7748 / server derivation', () async {
      final passphrase = await AnimeVerseCrypto.deriveSessionPassphrase(
        clientPrivateKeyBase64: base64.encode(
          _fromHex(
            '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a',
          ),
        ),
        clientPublicKeyBase64: base64.encode(
          _fromHex(
            '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a',
          ),
        ),
        serverPublicKeyBase64: base64.encode(
          _fromHex(
            'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f',
          ),
        ),
      );
      expect(passphrase, 'FRl9a30v+QjKTGc12D4O0JlMzwD/dtn30hNuTJd2Wxc=');
    });

    test('generateX25519KeyPair returns 32-byte raw keys', () async {
      final pair = await AnimeVerseCrypto.generateX25519KeyPair();
      expect(base64.decode(pair.privateKey), hasLength(32));
      expect(base64.decode(pair.publicKey), hasLength(32));
    });
  });
}

List<int> _fromHex(String hex) {
  final result = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    result.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return result;
}
