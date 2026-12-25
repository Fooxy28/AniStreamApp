/// Encrypted HTTP client for the AnimeLovers V3 API (`https://api.animeverse.id`).
///
/// Flow:
/// 1. `POST /api/v1/auth/handshake` with `X-Enc-Ver: 2` and a body encrypted
///    with [kAnimeVerseStaticKey] containing a raw X25519 public key.
/// 2. Derive the session passphrase (X25519 + HKDF-SHA256) and send every
///    subsequent request with `X-Enc-Ver: 3` + `X-Enc-Session`.
/// 3. Decrypt response bodies (OpenSSL `Salted__` AES-256-CBC) before JSON
///    decoding. Expired/unknown sessions (`HTTP 428`) trigger one re-handshake.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../utils/defensive_json.dart';
import 'animeverse_crypto.dart';
import 'animeverse_vault.dart';
import 'api_exception.dart';

/// Base URL of the AnimeLovers backend (decoded at runtime).
String get kAnimeVerseBaseUrl => AnimeVerseVault.baseUrl;

/// User-Agent used by the official AnimeLovers Android app (decoded at runtime).
String get kAnimeVerseUserAgent => AnimeVerseVault.userAgent;

/// Minimal persistence contract for the encrypted session state.
abstract class SessionStore {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> data);
  Future<void> clear();
}

/// Volatile in-memory store (used in tests and tooling).
class InMemorySessionStore implements SessionStore {
  Map<String, dynamic>? _data;

  @override
  Future<Map<String, dynamic>?> read() async => _data;

  @override
  Future<void> write(Map<String, dynamic> data) async {
    _data = data;
  }

  @override
  Future<void> clear() async {
    _data = null;
  }
}

class _Session {
  const _Session({
    required this.privateKey,
    required this.publicKey,
    required this.sessionId,
    required this.serverPublicKey,
    required this.passphrase,
    required this.expiresAt,
  });

  final String privateKey;
  final String publicKey;
  final String sessionId;
  final String serverPublicKey;
  final String passphrase;
  final int expiresAt;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'private_key': privateKey,
        'public_key': publicKey,
        'session_id': sessionId,
        'server_public_key': serverPublicKey,
        'passphrase': passphrase,
        'expires_at': expiresAt,
      };

  static _Session? fromMap(Map<String, dynamic>? map) {
    if (map == null) return null;
    final privateKey = map['private_key']?.toString() ?? '';
    final publicKey = map['public_key']?.toString() ?? '';
    final sessionId = map['session_id']?.toString() ?? '';
    final serverPublicKey = map['server_public_key']?.toString() ?? '';
    final passphrase = map['passphrase']?.toString() ?? '';
    final expiresAt = readInt(map, 'expires_at');
    if (privateKey.isEmpty ||
        publicKey.isEmpty ||
        sessionId.isEmpty ||
        serverPublicKey.isEmpty ||
        passphrase.isEmpty ||
        expiresAt <= 0) {
      return null;
    }
    return _Session(
      privateKey: privateKey,
      publicKey: publicKey,
      sessionId: sessionId,
      serverPublicKey: serverPublicKey,
      passphrase: passphrase,
      expiresAt: expiresAt,
    );
  }
}

/// Low-level encrypted client for `api.animeverse.id`.
class AnimeVerseClient {
  AnimeVerseClient({
    Dio? dio,
    SessionStore? store,
    String? baseUrl,
  })  : _dio = dio ?? _createDio(baseUrl ?? kAnimeVerseBaseUrl),
        _store = store ?? InMemorySessionStore();

  final Dio _dio;
  final SessionStore _store;

  _Session? _session;
  String? _clientPrivateKey;
  String? _clientPublicKey;
  Future<void>? _pendingSession;
  Future<void>? _pendingReset;

  static Dio _createDio(String baseUrl) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 15),
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 600,
        headers: <String, dynamic>{
          'User-Agent': kAnimeVerseUserAgent,
          'Accept': 'application/json',
        },
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        // Bypass system/Wi-Fi MITM proxies for encrypted API traffic.
        client.findProxy = (_) => 'DIRECT';
        return client;
      },
    );
    return dio;
  }

  /// Returns the decrypted response envelope (`{success, data, ...}`).
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) {
    return _request('GET', path, queryParameters: queryParameters);
  }

  /// Convenience wrapper returning only the `data` member of the envelope.
  Future<dynamic> getData(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final root = await getJson(path, queryParameters: queryParameters);
    return root['data'];
  }

  /// Ensures a valid encrypted session exists, performing the X25519 handshake
  /// when needed. Concurrent callers share the same in-flight handshake.
  Future<void> ensureSession() async {
    if (_session != null && !_isExpired(_session!)) {
      return;
    }

    if (_session == null) {
      final stored = await _store.read();
      final restored = _Session.fromMap(stored);
      if (restored != null && !_isExpired(restored)) {
        _session = restored;
        _clientPrivateKey = restored.privateKey;
        _clientPublicKey = restored.publicKey;
        return;
      }
      if (stored != null) {
        _clientPrivateKey = stored['private_key']?.toString();
        _clientPublicKey = stored['public_key']?.toString();
      }
    }

    await (_pendingSession ??= _handshake().whenComplete(() {
      _pendingSession = null;
    }));
  }

  bool _isExpired(_Session session) {
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return nowSeconds >= session.expiresAt - 120;
  }

  Future<void> _ensureKeyPair() async {
    if (_clientPrivateKey != null &&
        _clientPrivateKey!.isNotEmpty &&
        _clientPublicKey != null &&
        _clientPublicKey!.isNotEmpty) {
      return;
    }
    final pair = await AnimeVerseCrypto.generateX25519KeyPair();
    _clientPrivateKey = pair.privateKey;
    _clientPublicKey = pair.publicKey;
  }

  Future<void> _handshake() async {
    await _ensureKeyPair();

    final payload = jsonEncode(<String, dynamic>{
      'client_public_key': _clientPublicKey,
    });
    final encryptedBody = await AnimeVerseCrypto.encryptSalted(
      payload,
      kAnimeVerseStaticKey,
    );

    Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        AnimeVerseVault.handshakePath,
        data: encryptedBody,
        options: Options(
          headers: <String, dynamic>{
            'X-Enc-Ver': '2',
            'Content-Type': 'text/plain',
          },
        ),
      );
    } on DioException catch (error) {
      throw AppApiException.fromDioException(error);
    }

    final raw = (response.data ?? '').toString().trim();
    Map<String, dynamic>? root;
    try {
      final plain = await AnimeVerseCrypto.decryptSalted(
        raw,
        kAnimeVerseStaticKey,
      );
      root = asJsonMap(jsonDecode(plain));
    } catch (error) {
      throw AppApiException.parsing(
        technicalMessage:
            'Handshake response could not be decrypted (HTTP ${response.statusCode}): $error',
      );
    }

    if (response.statusCode != 200 || root['success'] != true) {
      final errorMap = asJsonMap(root['error']);
      throw AppApiException.api(
        statusCode: response.statusCode,
        code: errorMap['code']?.toString(),
        message: errorMap['message']?.toString(),
      );
    }

    final data = asJsonMap(root['data']);
    final sessionId = readString(data, 'session_id');
    final serverPublicKey = readString(data, 'server_public_key');
    if (sessionId.isEmpty || serverPublicKey.isEmpty) {
      throw AppApiException.parsing(
        technicalMessage: 'Handshake payload missing session_id/server_public_key',
      );
    }

    final passphrase = await AnimeVerseCrypto.deriveSessionPassphrase(
      clientPrivateKeyBase64: _clientPrivateKey!,
      clientPublicKeyBase64: _clientPublicKey!,
      serverPublicKeyBase64: serverPublicKey,
    );
    final expiresAt =
        readNullableInt(data, 'expires_at') ??
            (DateTime.now().millisecondsSinceEpoch ~/ 1000) +
                readInt(data, 'expires_in', fallback: 86400);

    final session = _Session(
      privateKey: _clientPrivateKey!,
      publicKey: _clientPublicKey!,
      sessionId: sessionId,
      serverPublicKey: serverPublicKey,
      passphrase: passphrase,
      expiresAt: expiresAt,
    );
    _session = session;
    await _store.write(session.toMap());
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? body,
    bool allowRetry = true,
  }) async {
    await ensureSession();
    final session = _session!;

    final encryptedBody = body == null
        ? null
        : await AnimeVerseCrypto.encryptSalted(
            jsonEncode(body),
            session.passphrase,
          );

    Response<dynamic> response;
    try {
      response = await _dio.request<dynamic>(
        path,
        queryParameters: queryParameters,
        data: encryptedBody,
        options: Options(
          method: method,
          headers: <String, dynamic>{
            'X-Enc-Ver': '3',
            'X-Enc-Session': session.sessionId,
            if (encryptedBody != null) 'Content-Type': 'text/plain',
          },
        ),
      );
    } on DioException catch (error) {
      throw AppApiException.fromDioException(error);
    }

    final decoded = await _decodeResponse(response, session.passphrase);
    final errorCode = _errorCode(decoded);

    if (allowRetry &&
        (response.statusCode == 428 || errorCode == 'ENC_SESSION_REQUIRED')) {
      await _resetSessionIfCurrent(session.sessionId);
      await ensureSession();
      return _request(
        method,
        path,
        queryParameters: queryParameters,
        body: body,
        allowRetry: false,
      );
    }

    if (decoded == null) {
      throw AppApiException.api(
        statusCode: response.statusCode,
        message: 'Unable to decode encrypted response body',
      );
    }

    if ((response.statusCode ?? 500) >= 400 || decoded['success'] == false) {
      final errorMap = asJsonMap(decoded['error']);
      throw AppApiException.api(
        statusCode: response.statusCode,
        code: errorMap['code']?.toString(),
        message: errorMap['message']?.toString(),
      );
    }

    return decoded;
  }

  Future<void> _resetSessionIfCurrent(String failedSessionId) async {
    if (_pendingReset != null) {
      await _pendingReset;
      return;
    }
    if (_session == null || _session!.sessionId != failedSessionId) {
      return;
    }
    _session = null;
    _clientPrivateKey = null;
    _clientPublicKey = null;
    final resetFuture = _store.clear();
    _pendingReset = resetFuture;
    try {
      await resetFuture;
    } finally {
      _pendingReset = null;
    }
  }

  String? _errorCode(Map<String, dynamic>? decoded) {
    if (decoded == null) return null;
    final error = asJsonMap(decoded['error']);
    return error['code']?.toString();
  }

  Future<Map<String, dynamic>?> _decodeResponse(
    Response<dynamic> response,
    String passphrase,
  ) async {
    final text = (response.data ?? '').toString().trim();
    if (text.isEmpty) return null;

    try {
      final plain = await AnimeVerseCrypto.decryptSalted(text, passphrase);
      final value = jsonDecode(plain);
      if (value is Map) return asJsonMap(value);
    } catch (_) {
      // Fall through to plaintext JSON (e.g. bare router 404 responses).
    }

    try {
      final value = jsonDecode(text);
      if (value is Map) return asJsonMap(value);
    } catch (_) {
      // Not JSON at all.
    }
    return null;
  }
}
