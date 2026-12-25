import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:anistream_app/core/network/animeverse_client.dart';
import 'package:anistream_app/core/network/animeverse_crypto.dart';
import 'package:anistream_app/core/network/animeverse_session_store.dart';
import 'package:anistream_app/core/network/animeverse_vault.dart';
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Concurrent428Adapter implements HttpClientAdapter {
  int handshakeCount = 0;
  final Map<String, String> _sessionPassphrases = <String, String>{};
  int _expiredRequestsReceived = 0;
  final Completer<void> _bothExpiredArrived = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/api/v1/auth/handshake') {
      handshakeCount++;
      final sessionId = 'sess-$handshakeCount';

      final bodyText = options.data.toString();
      final decrypted = await AnimeVerseCrypto.decryptSalted(
        bodyText,
        kAnimeVerseStaticKey,
      );
      final reqJson = jsonDecode(decrypted) as Map<String, dynamic>;
      final clientPub = reqJson['client_public_key'] as String;

      final serverPair = await AnimeVerseCrypto.generateX25519KeyPair();
      final x25519 = X25519();
      final serverKeyPair = await x25519.newKeyPairFromSeed(
        base64.decode(serverPair.privateKey),
      );
      final sharedSecret = await x25519.sharedSecretKey(
        keyPair: serverKeyPair,
        remotePublicKey: SimplePublicKey(
          base64.decode(clientPub),
          type: KeyPairType.x25519,
        ),
      );
      final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
      final derived = await hkdf.deriveKey(
        secretKey: sharedSecret,
        nonce: <int>[
          ...base64.decode(clientPub),
          ...base64.decode(serverPair.publicKey),
        ],
        info: utf8.encode(kAnimeVerseHkdfInfo),
      );
      final passphrase = base64.encode(await derived.extractBytes());
      _sessionPassphrases[sessionId] = passphrase;

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final responsePayload = await AnimeVerseCrypto.encryptSalted(
        jsonEncode(<String, dynamic>{
          'success': true,
          'data': <String, dynamic>{
            'session_id': sessionId,
            'server_public_key': serverPair.publicKey,
            'expires_at': now + 3600,
          },
        }),
        kAnimeVerseStaticKey,
      );
      return ResponseBody.fromString(
        responsePayload,
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['text/plain'],
        },
      );
    }

    final sessionId = options.headers['X-Enc-Session']?.toString() ?? '';
    final passphrase = _sessionPassphrases[sessionId] ?? '';

    if (sessionId == 'sess-1') {
      _expiredRequestsReceived++;
      if (_expiredRequestsReceived >= 2 && !_bothExpiredArrived.isCompleted) {
        _bothExpiredArrived.complete();
      }
      await _bothExpiredArrived.future.timeout(const Duration(seconds: 2));

      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'success': false,
          'error': <String, dynamic>{
            'code': 'ENC_SESSION_REQUIRED',
            'message': 'Session expired',
          },
        }),
        428,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }

    final encrypted = await AnimeVerseCrypto.encryptSalted(
      jsonEncode(<String, dynamic>{
        'success': true,
        'data': <Map<String, dynamic>>[
          <String, dynamic>{'url': 'ok-series', 'judul': 'OK Series'},
        ],
      }),
      passphrase,
    );
    return ResponseBody.fromString(
      encrypted,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('concurrent HTTP 428 responses perform only a single re-handshake',
      () async {
    final adapter = _Concurrent428Adapter();
    final dio = Dio(
      BaseOptions(
        baseUrl: kAnimeVerseBaseUrl,
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 600,
      ),
    )..httpClientAdapter = adapter;

    final client = AnimeVerseClient(
      dio: dio,
      store: InMemorySessionStore(),
    );

    // Prime initial session (sess-1).
    await client.ensureSession();
    expect(adapter.handshakeCount, 1);

    // Fire two concurrent requests using sess-1; both receive HTTP 428.
    final results = await Future.wait(<Future<Map<String, dynamic>>>[
      client.getJson('/api/v1/series/ongoing'),
      client.getJson('/api/v1/series/ongoing'),
    ]);

    expect(results, hasLength(2));
    expect(results[0]['success'], isTrue);
    expect(results[1]['success'], isTrue);
    // Only 1 initial handshake + 1 shared re-handshake.
    expect(adapter.handshakeCount, 2);
  });

  test('AnimeVerseVault decodes obfuscated API constants accurately', () {
    expect(AnimeVerseVault.baseUrl, 'https://api.animeverse.id');
    expect(AnimeVerseVault.userAgent, 'AnimeLovers/1.3.6');
    expect(AnimeVerseVault.staticKey, hasLength(64));
    expect(AnimeVerseVault.hkdfInfo, 'anilovers-enc-session-v3');
    expect(AnimeVerseVault.handshakePath, '/api/v1/auth/handshake');
    expect(AnimeVerseVault.sessionStoragePassphrase.length, greaterThanOrEqualTo(32));
  });

  test('SharedPreferencesSessionStore encrypts session payload at rest',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final store = SharedPreferencesSessionStore(prefs);

    const payload = <String, dynamic>{
      'private_key': 'secret-priv-key',
      'public_key': 'secret-pub-key',
      'session_id': 'sess-xyz-123',
      'server_public_key': 'srv-pub-key',
      'passphrase': 'derived-passphrase-value',
      'expires_at': 1999999999,
    };
    await store.write(payload);

    final raw = prefs.getString(SharedPreferencesSessionStore.storageKey) ?? '';
    expect(raw, isNotEmpty);
    expect(raw, isNot(contains('secret-priv-key')));
    expect(raw, isNot(contains('derived-passphrase-value')));
    expect(raw, isNot(contains('sess-xyz-123')));

    final restored = await store.read();
    expect(restored, equals(payload));
  });
}
