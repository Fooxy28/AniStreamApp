/// Cryptography primitives for the AnimeLovers V3 API (`api.animeverse.id`).
///
/// Transport format (reverse-engineered from `libapp.so`):
///
/// ```
/// body = base64("Salted__" + salt8 + AES-256-CBC-PKCS7(plaintext))
/// key|iv = EVP_BytesToKey(MD5, passphrase, salt)  // 32 + 16 bytes
/// ```
///
/// Handshake uses a hard-coded 64-char passphrase ([staticKey]); data requests
/// use `base64(HKDF-SHA256(X25519(clientPriv, serverPub),
/// salt = clientPub || serverPub, info = "anilovers-enc-session-v3", L = 32))`.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

/// Hard-coded handshake passphrase embedded in AnimeLovers `libapp.so`.
const String kAnimeVerseStaticKey =
    'TIR9cVnmr1rxOqtGIztdGy2UX704PbZ2EHoJAhyeojolU3IZxZ4YEaPQcawSXvLq';

/// HKDF info label embedded in AnimeLovers `libapp.so`.
const String kAnimeVerseHkdfInfo = 'anilovers-enc-session-v3';

/// Static helpers for the AnimeLovers encrypted transport.
class AnimeVerseCrypto {
  AnimeVerseCrypto._();

  static const String _saltedPrefix = 'Salted__';
  static const int _saltLength = 8;

  static final AesCbc _aes = AesCbc.with256bits(
    macAlgorithm: MacAlgorithm.empty,
  );

  static final Random _random = Random.secure();

  /// Cryptographically secure random bytes.
  static Uint8List randomBytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _random.nextInt(256);
    }
    return bytes;
  }

  /// OpenSSL `EVP_BytesToKey` with MD5 (legacy `Salted__` KDF).
  ///
  /// Produces 48 bytes by default: 32-byte AES-256 key + 16-byte CBC IV.
  static List<int> evpBytesToKey(
    List<int> passphrase,
    List<int> salt, {
    int length = 48,
  }) {
    final output = <int>[];
    var previous = <int>[];
    while (output.length < length) {
      final input = <int>[...previous, ...passphrase, ...salt];
      previous = crypto.md5.convert(input).bytes;
      output.addAll(previous);
    }
    return output.sublist(0, length);
  }

  /// Encrypts [plaintext] with [passphrase] and returns base64 OpenSSL
  /// `Salted__` ciphertext.
  static Future<String> encryptSalted(
    String plaintext,
    String passphrase,
  ) async {
    final salt = randomBytes(_saltLength);
    final keyIv = evpBytesToKey(utf8.encode(passphrase), salt);
    final key = keyIv.sublist(0, 32);
    final iv = keyIv.sublist(32, 48);
    final box = await _aes.encrypt(
      utf8.encode(plaintext),
      secretKey: SecretKey(key),
      nonce: iv,
    );
    final output = BytesBuilder(copy: false)
      ..add(utf8.encode(_saltedPrefix))
      ..add(salt)
      ..add(box.cipherText);
    return base64.encode(output.toBytes());
  }

  /// Decrypts a base64 OpenSSL `Salted__` ciphertext with [passphrase].
  static Future<String> decryptSalted(
    String ciphertextBase64,
    String passphrase,
  ) async {
    final raw = base64.decode(ciphertextBase64.trim());
    if (raw.length < 16 ||
        String.fromCharCodes(raw.sublist(0, 8)) != _saltedPrefix) {
      throw const FormatException('Not an OpenSSL Salted__ ciphertext');
    }
    final salt = raw.sublist(8, 16);
    final ciphertext = raw.sublist(16);
    final keyIv = evpBytesToKey(utf8.encode(passphrase), salt);
    final key = keyIv.sublist(0, 32);
    final iv = keyIv.sublist(32, 48);
    final plain = await _aes.decrypt(
      SecretBox(ciphertext, nonce: iv, mac: Mac.empty),
      secretKey: SecretKey(key),
    );
    return utf8.decode(plain);
  }

  /// Generates a new X25519 key pair, returned as base64 raw keys.
  static Future<({String privateKey, String publicKey})>
      generateX25519KeyPair() async {
    final keyPair = await X25519().newKeyPair();
    final privateBytes = await keyPair.extractPrivateKeyBytes();
    final publicKey = await keyPair.extractPublicKey();
    return (
      privateKey: base64.encode(privateBytes),
      publicKey: base64.encode(publicKey.bytes),
    );
  }

  /// Derives the base64 session passphrase from the client key pair and the
  /// server's raw X25519 public key.
  static Future<String> deriveSessionPassphrase({
    required String clientPrivateKeyBase64,
    required String clientPublicKeyBase64,
    required String serverPublicKeyBase64,
  }) async {
    final x25519 = X25519();
    final clientPrivate = base64.decode(clientPrivateKeyBase64);
    final clientPublic = base64.decode(clientPublicKeyBase64);
    final serverPublic = base64.decode(serverPublicKeyBase64);

    final keyPair = await x25519.newKeyPairFromSeed(clientPrivate);
    final sharedSecret = await x25519.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: SimplePublicKey(
        serverPublic,
        type: KeyPairType.x25519,
      ),
    );
    final sharedBytes = await sharedSecret.extractBytes();

    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final derived = await hkdf.deriveKey(
      secretKey: SecretKey(sharedBytes),
      nonce: <int>[...clientPublic, ...serverPublic],
      info: utf8.encode(kAnimeVerseHkdfInfo),
    );
    final sessionKey = await derived.extractBytes();
    return base64.encode(sessionKey);
  }
}
