import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/network/animeverse_client.dart';
import '../../core/services/background_download_bridge.dart';
import '../../core/storage/download_store.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../features/player/player_device_controls.dart';
import 'app_providers.dart';

/// Immutable snapshot of all download records plus fast lookup maps.
class DownloadsState {
  DownloadsState({required List<DownloadedEpisode> items})
      : items = List<DownloadedEpisode>.unmodifiable(items),
        byEpisodeId = Map<String, DownloadedEpisode>.unmodifiable({
          for (final item in items) item.episodeId: item,
        });

  final List<DownloadedEpisode> items;
  final Map<String, DownloadedEpisode> byEpisodeId;

  List<DownloadedEpisode> get activeOrFailedItems => items
      .where((e) => e.status != DownloadStatus.completed)
      .toList(growable: false);

  List<DownloadedEpisode> get completedItems =>
      items.where((e) => e.isCompleted).toList(growable: false);

  int get activeCount => items.where((e) => e.isActive).length;

  int get totalCompletedBytes =>
      completedItems.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  /// Groups ONLY completed episodes by animeId.
  List<DownloadedAnimeGroup> completedAnimeGroups({String? contentTypeFilter}) {
    final map = <String, List<DownloadedEpisode>>{};
    for (final item in completedItems) {
      if (contentTypeFilter == 'anime' && item.isDonghua) continue;
      if (contentTypeFilter == 'donghua' && !item.isDonghua) continue;
      map.putIfAbsent(item.animeId, () => <DownloadedEpisode>[]).add(item);
    }

    final groups = <DownloadedAnimeGroup>[];
    for (final entry in map.entries) {
      final eps = entry.value
        ..sort((a, b) {
          final na = a.episodeNumber;
          final nb = b.episodeNumber;
          if (na != null && nb != null && na != nb) return na.compareTo(nb);
          return a.createdAt.compareTo(b.createdAt);
        });
      final first = eps.first;
      groups.add(
        DownloadedAnimeGroup(
          animeId: entry.key,
          animeTitle: first.animeTitle,
          animePoster: first.animePoster,
          contentType: first.contentType,
          episodes: List<DownloadedEpisode>.unmodifiable(eps),
          totalBytes: eps.fold<int>(0, (s, e) => s + e.sizeBytes),
        ),
      );
    }

    groups.sort((a, b) {
      final ta = a.episodes.last.completedAt ?? a.episodes.last.createdAt;
      final tb = b.episodes.last.completedAt ?? b.episodes.last.createdAt;
      return tb.compareTo(ta);
    });
    return List<DownloadedAnimeGroup>.unmodifiable(groups);
  }

  /// Returns downloaded episodes for one anime, sorted ascending by episode number.
  List<DownloadedEpisode> completedEpisodesForAnime(String animeId) {
    final list = completedItems
        .where((e) => e.animeId == animeId)
        .toList()
      ..sort((a, b) {
        final na = a.episodeNumber;
        final nb = b.episodeNumber;
        if (na != null && nb != null && na != nb) return na.compareTo(nb);
        return a.createdAt.compareTo(b.createdAt);
      });
    return List<DownloadedEpisode>.unmodifiable(list);
  }
}

/// Request payload for queueing an in-app episode download.
class DownloadRequest {
  const DownloadRequest({
    required this.episodeId,
    required this.animeId,
    required this.animeTitle,
    required this.animePoster,
    required this.contentType,
    required this.episodeLabel,
    this.episodeNumber,
    required this.resolution,
    this.directDownloadUrls,
  });

  final String episodeId;
  final String animeId;
  final String animeTitle;
  final String animePoster;
  final String contentType;
  final String episodeLabel;
  final double? episodeNumber;
  final String resolution;
  final List<String>? directDownloadUrls;
}

/// Provides the `SharedPreferences`-backed [DownloadStore].
final downloadStoreProvider = Provider<DownloadStore>(
  (ref) => DownloadStore(ref.watch(sharedPreferencesProvider)),
);

/// Manages in-app offline downloads stored inside private app documents dir
/// (with a `.nomedia` marker so Android Gallery never indexes them).
class DownloadsNotifier extends Notifier<DownloadsState> {
  static const int _maxConcurrent = 2;
  static const int _maxConcurrentResolve = 3;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 10),
      followRedirects: true,
      maxRedirects: 5,
      headers: <String, String>{
        'User-Agent': kAnimeVerseUserAgent,
      },
    ),
  );

  final Map<String, CancelToken> _cancelTokens = <String, CancelToken>{};
  final Map<String, List<String>> _prefetchedUrls = <String, List<String>>{};
  final List<String> _queue = <String>[];
  final Set<String> _resolvingIds = <String>{};
  StreamSubscription<Map<String, dynamic>>? _bgSub;
  int _activeWorkers = 0;

  DownloadStore get _store => ref.read(downloadStoreProvider);

  @override
  DownloadsState build() {
    final loaded = _store.loadAll(preserveActiveStatus: true);
    var changed = false;
    final reconciled = loaded.map((item) {
      if (!item.isActive) return item;
      final completed = _tryPromoteCompletedFileSync(item);
      if (completed != null) {
        changed = true;
        return completed;
      }
      if (!BackgroundDownloadBridge.isSupported) {
        changed = true;
        return item.copyWith(
          status: DownloadStatus.failed,
          errorMessage: 'Unduhan terhenti. Ketuk coba lagi.',
        );
      }
      return item;
    }).toList(growable: false);

    if (changed) {
      unawaited(_store.saveAll(reconciled));
    }

    if (BackgroundDownloadBridge.isSupported) {
      _bgSub = BackgroundDownloadBridge.events().listen(
        _handleNativeEvent,
        onError: (_) {},
      );
      unawaited(Future<void>.microtask(syncFromBackground));
    }

    ref.onDispose(() {
      unawaited(_bgSub?.cancel());
      _bgSub = null;
      // Do not cancel native foreground service tasks on provider dispose.
      for (final token in _cancelTokens.values) {
        token.cancel('dispose');
      }
      _cancelTokens.clear();
      _dio.close(force: false);
    });
    return DownloadsState(items: reconciled);
  }

  DownloadedEpisode? _tryPromoteCompletedFileSync(DownloadedEpisode item) {
    if (item.localFilePath.isEmpty) return null;
    try {
      final file = File(item.localFilePath);
      if (file.existsSync()) {
        final size = file.lengthSync();
        if (size > 1024) {
          return item.copyWith(
            status: DownloadStatus.completed,
            receivedBytes: size,
            totalBytes: size,
            completedAt: file.lastModifiedSync(),
            clearError: true,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<DownloadedEpisode?> _tryPromoteCompletedFile(
    DownloadedEpisode item,
  ) async {
    if (item.localFilePath.isEmpty) return null;
    try {
      final file = File(item.localFilePath);
      if (await file.exists()) {
        final size = await file.length();
        if (size > 1024) {
          return item.copyWith(
            status: DownloadStatus.completed,
            receivedBytes: size,
            totalBytes: size,
            completedAt: await file.lastModified(),
            clearError: true,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Reconciles in-memory state with active/finished Android service tasks.
  Future<void> syncFromBackground() async {
    if (!BackgroundDownloadBridge.isSupported) return;
    final nativeTasks = await BackgroundDownloadBridge.getTasks();
    final byId = <String, Map<String, dynamic>>{
      if (nativeTasks != null)
        for (final t in nativeTasks)
          if (t['episodeId'] is String) t['episodeId'] as String: t,
    };

    var changed = false;
    var shouldPersist = false;
    final next = <DownloadedEpisode>[];

    for (final item in state.items) {
      final native = byId[item.episodeId];
      if (native != null) {
        final updated = await _applyNativeSnapshot(item, native);
        if (updated != null) {
          next.add(updated.item);
          changed = true;
          shouldPersist = shouldPersist || updated.persist;
        } else {
          next.add(item);
        }
        continue;
      }

      if (item.isActive &&
          !_resolvingIds.contains(item.episodeId) &&
          !_queue.contains(item.episodeId)) {
        final promoted = await _tryPromoteCompletedFile(item);
        if (promoted != null) {
          next.add(promoted);
          changed = true;
          shouldPersist = true;
          continue;
        }
        if (nativeTasks != null) {
          next.add(
            item.copyWith(
              status: DownloadStatus.failed,
              errorMessage: 'Unduhan terhenti. Ketuk coba lagi.',
            ),
          );
          changed = true;
          shouldPersist = true;
          continue;
        }
      }

      next.add(item);
    }

    if (changed && ref.mounted) {
      _emit(next, persist: shouldPersist);
    }
  }

  void _handleNativeEvent(Map<String, dynamic> event) {
    final episodeId = event['episodeId']?.toString();
    if (episodeId == null || episodeId.isEmpty) return;
    final statusName = event['status']?.toString() ?? '';
    if (statusName == 'cancelled') return;

    final existing = state.byEpisodeId[episodeId];
    if (existing == null) return;

    final received = _asInt(event['receivedBytes']) ?? existing.receivedBytes;
    final total = _asInt(event['totalBytes']) ?? existing.totalBytes;
    final rawReso = event['resolution']?.toString();
    final reso = (rawReso != null && rawReso.isNotEmpty)
        ? rawReso
        : existing.resolution;
    final errorMsg = event['errorMessage']?.toString();

    if (statusName == 'queued') {
      _updateItem(
        episodeId,
        (old) => old.copyWith(
          status: DownloadStatus.queued,
          resolution: reso,
          clearError: true,
        ),
        persist: false,
      );
    } else if (statusName == 'downloading') {
      _updateItem(
        episodeId,
        (old) => old.copyWith(
          status: DownloadStatus.downloading,
          resolution: reso,
          receivedBytes: received,
          totalBytes: total > 0 ? total : old.totalBytes,
          clearError: true,
        ),
        persist: false,
      );
    } else if (statusName == 'completed') {
      final finalSize = total > 0 ? total : received;
      _updateItem(
        episodeId,
        (old) => old.copyWith(
          status: DownloadStatus.completed,
          resolution: reso,
          receivedBytes: finalSize,
          totalBytes: finalSize,
          completedAt: DateTime.now(),
          clearError: true,
        ),
        persist: true,
      );
    } else if (statusName == 'failed') {
      _updateItem(
        episodeId,
        (old) => old.copyWith(
          status: DownloadStatus.failed,
          resolution: reso,
          errorMessage: errorMsg ?? 'Gagal mengunduh dari semua server. Ketuk coba lagi.',
        ),
        persist: true,
      );
    }
  }

  Future<({DownloadedEpisode item, bool persist})?> _applyNativeSnapshot(
    DownloadedEpisode item,
    Map<String, dynamic> native,
  ) async {
    final statusName = native['status']?.toString() ?? '';
    final received = _asInt(native['receivedBytes']) ?? item.receivedBytes;
    final total = _asInt(native['totalBytes']) ?? item.totalBytes;
    final rawReso = native['resolution']?.toString();
    final reso =
        (rawReso != null && rawReso.isNotEmpty) ? rawReso : item.resolution;
    final errorMsg = native['errorMessage']?.toString();

    if (statusName == 'queued' || statusName == 'downloading') {
      final nextStatus = statusName == 'queued'
          ? DownloadStatus.queued
          : DownloadStatus.downloading;
      if (item.status == nextStatus &&
          item.receivedBytes == received &&
          item.totalBytes == (total > 0 ? total : item.totalBytes) &&
          item.resolution == reso) {
        return null;
      }
      return (
        item: item.copyWith(
          status: nextStatus,
          resolution: reso,
          receivedBytes: received,
          totalBytes: total > 0 ? total : item.totalBytes,
          clearError: true,
        ),
        persist: false,
      );
    }
    if (statusName == 'completed') {
      if (item.status == DownloadStatus.completed) return null;
      var size = total > 0 ? total : received;
      if (size <= 0) {
        final promoted = await _tryPromoteCompletedFile(item);
        if (promoted != null) {
          return (item: promoted.copyWith(resolution: reso), persist: true);
        }
      }
      return (
        item: item.copyWith(
          status: DownloadStatus.completed,
          resolution: reso,
          receivedBytes: size,
          totalBytes: size,
          completedAt: DateTime.now(),
          clearError: true,
        ),
        persist: true,
      );
    }
    if (statusName == 'failed') {
      final msg =
          errorMsg ?? 'Gagal mengunduh dari semua server. Ketuk coba lagi.';
      if (item.status == DownloadStatus.failed && item.errorMessage == msg) {
        return null;
      }
      return (
        item: item.copyWith(
          status: DownloadStatus.failed,
          resolution: reso,
          errorMessage: msg,
        ),
        persist: true,
      );
    }
    return null;
  }

  int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw);
    return null;
  }

  Future<Directory> _downloadsRoot() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}downloads');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final nomedia = File('${dir.path}${Platform.pathSeparator}.nomedia');
    if (!await nomedia.exists()) {
      await nomedia.writeAsString('');
    }
    return dir;
  }

  String _safeSegment(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return cleaned.isEmpty ? 'item' : cleaned;
  }

  /// Enqueues a single episode download. Returns `null` on success, or an
  /// Indonesian user-facing error message if blocked (e.g. Wi-Fi only).
  Future<String?> enqueueEpisode(DownloadRequest request) async {
    return enqueueBatch(<DownloadRequest>[request]);
  }

  /// Enqueues multiple episodes at once for batch downloading.
  Future<String?> enqueueBatch(List<DownloadRequest> requests) async {
    if (requests.isEmpty) return null;

    final settings = ref.read(appSettingsProvider);
    if (settings.downloadWifiOnly) {
      final onWifi = await PlayerDeviceControls.isWifi();
      if (!onWifi) {
        return 'Pengaturan "Download hanya via Wi-Fi" aktif. Hubungkan ke Wi-Fi terlebih dahulu.';
      }
    }

    final root = await _downloadsRoot();
    final nextItems = List<DownloadedEpisode>.from(state.items);

    for (final req in requests) {
      final existingIdx =
          nextItems.indexWhere((e) => e.episodeId == req.episodeId);
      if (existingIdx >= 0) {
        final existing = nextItems[existingIdx];
        if (existing.isCompleted || existing.isActive) {
          continue;
        }
        nextItems.removeAt(existingIdx);
      }

      final animeDir = Directory(
        '${root.path}${Platform.pathSeparator}${_safeSegment(req.animeId)}',
      );
      if (!await animeDir.exists()) {
        await animeDir.create(recursive: true);
      }
      final filePath =
          '${animeDir.path}${Platform.pathSeparator}${_safeSegment(req.episodeId)}.mp4';

      if (req.directDownloadUrls != null && req.directDownloadUrls!.isNotEmpty) {
        _prefetchedUrls[req.episodeId] = req.directDownloadUrls!;
      }

      nextItems.insert(
        0,
        DownloadedEpisode(
          episodeId: req.episodeId,
          animeId: req.animeId,
          animeTitle: req.animeTitle,
          animePoster: req.animePoster,
          contentType: normalizeContentTypeKey(req.contentType),
          episodeLabel: req.episodeLabel,
          episodeNumber: req.episodeNumber ??
              extractEpisodeNumber(req.episodeLabel, req.episodeId),
          resolution: req.resolution,
          localFilePath: filePath,
          status: DownloadStatus.queued,
          createdAt: DateTime.now(),
        ),
      );
      if (!_queue.contains(req.episodeId)) {
        _queue.add(req.episodeId);
      }
    }

    _emit(nextItems, persist: true);
    if (BackgroundDownloadBridge.isSupported) {
      unawaited(BackgroundDownloadBridge.requestNotificationPermission());
    }
    _pumpQueue();
    return null;
  }

  /// Retries a failed download record.
  Future<String?> retry(String episodeId) async {
    final item = state.byEpisodeId[episodeId];
    if (item == null) return null;

    final settings = ref.read(appSettingsProvider);
    if (settings.downloadWifiOnly) {
      final onWifi = await PlayerDeviceControls.isWifi();
      if (!onWifi) {
        return 'Hubungkan ke Wi-Fi untuk melanjutkan unduhan.';
      }
    }

    _updateItem(
      episodeId,
      (old) => old.copyWith(
        status: DownloadStatus.queued,
        receivedBytes: 0,
        clearError: true,
      ),
      persist: true,
    );
    if (!_queue.contains(episodeId)) {
      _queue.add(episodeId);
    }
    if (BackgroundDownloadBridge.isSupported) {
      unawaited(BackgroundDownloadBridge.requestNotificationPermission());
    }
    _pumpQueue();
    return null;
  }

  /// Cancels an active or queued download and removes its temp file & entry.
  Future<void> cancel(String episodeId) async {
    _queue.remove(episodeId);
    _resolvingIds.remove(episodeId);
    final token = _cancelTokens.remove(episodeId);
    token?.cancel('user_cancelled');
    _prefetchedUrls.remove(episodeId);
    await BackgroundDownloadBridge.cancelTask(episodeId);
    await deleteEpisode(episodeId);
  }

  /// Deletes a downloaded episode (both local file and metadata).
  Future<void> deleteEpisode(String episodeId) async {
    final existing = state.byEpisodeId[episodeId];
    if (existing != null) {
      await _safeDeleteFile(existing.localFilePath);
      await _safeDeleteFile('${existing.localFilePath}.part');
    }
    final next = state.items
        .where((e) => e.episodeId != episodeId)
        .toList(growable: false);
    _emit(next, persist: true);
  }

  /// Deletes all downloaded episodes for one anime.
  Future<void> deleteAnime(String animeId) async {
    final targets = state.items.where((e) => e.animeId == animeId).toList();
    for (final item in targets) {
      _queue.remove(item.episodeId);
      _resolvingIds.remove(item.episodeId);
      _cancelTokens.remove(item.episodeId)?.cancel('deleted');
      await BackgroundDownloadBridge.cancelTask(item.episodeId);
      await _safeDeleteFile(item.localFilePath);
      await _safeDeleteFile('${item.localFilePath}.part');
    }
    final next = state.items
        .where((e) => e.animeId != animeId)
        .toList(growable: false);
    _emit(next, persist: true);
  }

  /// Deletes all downloaded files and clears download history.
  Future<void> deleteAll() async {
    _queue.clear();
    _resolvingIds.clear();
    for (final token in _cancelTokens.values) {
      token.cancel('delete_all');
    }
    _cancelTokens.clear();
    await BackgroundDownloadBridge.cancelAll();
    for (final item in state.items) {
      await _safeDeleteFile(item.localFilePath);
      await _safeDeleteFile('${item.localFilePath}.part');
    }
    _emit(const <DownloadedEpisode>[], persist: true);
  }

  Future<void> _safeDeleteFile(String path) async {
    if (path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  void _pumpQueue() {
    final limit = BackgroundDownloadBridge.isSupported
        ? _maxConcurrentResolve
        : _maxConcurrent;
    while (_activeWorkers < limit && _queue.isNotEmpty) {
      final episodeId = _queue.removeAt(0);
      final record = state.byEpisodeId[episodeId];
      if (record == null || record.status != DownloadStatus.queued) {
        continue;
      }
      _activeWorkers++;
      _resolvingIds.add(episodeId);
      unawaited(
        _runDownload(episodeId).whenComplete(() {
          _resolvingIds.remove(episodeId);
          _activeWorkers--;
          _pumpQueue();
        }),
      );
    }
  }

  Future<void> _runDownload(String episodeId) async {
    final initial = state.byEpisodeId[episodeId];
    if (initial == null) return;

    final token = CancelToken();
    _cancelTokens[episodeId] = token;

    _updateItem(
      episodeId,
      (old) => old.copyWith(
        status: DownloadStatus.downloading,
        clearError: true,
      ),
      persist: false,
    );

    try {
      // Resolve optimal servers for the chosen resolution automatically.
      var candidateUrls = _prefetchedUrls.remove(episodeId) ?? const <String>[];
      var chosenReso = initial.resolution;
      if (candidateUrls.isEmpty) {
        final detail =
            await ref.read(animeRepositoryProvider).getEpisodeDetail(episodeId);
        final group = detail.findBestDownloadGroup(initial.resolution);
        if (group != null) {
          chosenReso = group.title;
          candidateUrls = group.urls.map((m) => m.url).toList(growable: false);
        } else if (detail.defaultStreamingUrl.isNotEmpty) {
          candidateUrls = <String>[detail.defaultStreamingUrl];
        }
      }

      if (candidateUrls.isEmpty) {
        throw Exception('Link unduhan tidak tersedia.');
      }

      if (BackgroundDownloadBridge.isSupported) {
        final handedOff = await BackgroundDownloadBridge.enqueueTask(
          episodeId: episodeId,
          animeTitle: initial.animeTitle,
          episodeLabel: initial.episodeLabel,
          resolution: chosenReso,
          localFilePath: initial.localFilePath,
          urls: candidateUrls,
          userAgent: kAnimeVerseUserAgent,
        );
        if (handedOff) {
          if (!token.isCancelled && ref.mounted) {
            _updateItem(
              episodeId,
              (old) => old.copyWith(
                resolution: chosenReso,
                clearError: true,
              ),
              persist: true,
            );
          }
          return;
        }
      }

      final partPath = '${initial.localFilePath}.part';
      Object? lastError;
      var downloaded = false;

      for (final rawUrl in candidateUrls) {
        if (token.isCancelled) return;
        try {
          await _safeDeleteFile(partPath);
          var lastEmitMs = 0;
          var lastPct = -1;

          await _dio.download(
            rawUrl,
            partPath,
            cancelToken: token,
            deleteOnError: true,
            onReceiveProgress: (received, total) {
              if (token.isCancelled) return;
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              final pct = total > 0 ? ((received * 100) ~/ total) : -1;
              if (nowMs - lastEmitMs < 280 &&
                  (pct < 0 || (pct - lastPct).abs() < 2) &&
                  received < total) {
                return;
              }
              lastEmitMs = nowMs;
              lastPct = pct;
              _updateItem(
                episodeId,
                (old) => old.copyWith(
                  resolution: chosenReso,
                  receivedBytes: received,
                  totalBytes: total > 0 ? total : old.totalBytes,
                ),
                persist: false,
              );
            },
          );

          final partFile = File(partPath);
          final size = await partFile.length();
          if (size <= 1024) {
            throw Exception('Berkas unduhan kosong atau tidak valid.');
          }
          final finalFile = File(initial.localFilePath);
          if (await finalFile.exists()) {
            await finalFile.delete();
          }
          await partFile.rename(initial.localFilePath);

          _updateItem(
            episodeId,
            (old) => old.copyWith(
              resolution: chosenReso,
              status: DownloadStatus.completed,
              receivedBytes: size,
              totalBytes: size,
              completedAt: DateTime.now(),
              clearError: true,
            ),
            persist: true,
          );
          downloaded = true;
          break;
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) return;
          lastError = e;
        } catch (e) {
          lastError = e;
        }
      }

      if (!downloaded && !token.isCancelled) {
        await _safeDeleteFile(partPath);
        _updateItem(
          episodeId,
          (old) => old.copyWith(
            status: DownloadStatus.failed,
            errorMessage: 'Gagal mengunduh dari semua server. Ketuk coba lagi.',
          ),
          persist: true,
        );
        // ignore: unused_local_variable
        final _ = lastError;
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      _updateItem(
        episodeId,
        (old) => old.copyWith(
          status: DownloadStatus.failed,
          errorMessage: 'Koneksi gagal saat menyiapkan unduhan.',
        ),
        persist: true,
      );
    } catch (_) {
      if (token.isCancelled) return;
      _updateItem(
        episodeId,
        (old) => old.copyWith(
          status: DownloadStatus.failed,
          errorMessage: 'Gagal memulai unduhan. Silakan coba lagi.',
        ),
        persist: true,
      );
    } finally {
      _cancelTokens.remove(episodeId);
    }
  }

  void _updateItem(
    String episodeId,
    DownloadedEpisode Function(DownloadedEpisode) transform, {
    required bool persist,
  }) {
    final next = state.items
        .map((e) => e.episodeId == episodeId ? transform(e) : e)
        .toList(growable: false);
    _emit(next, persist: persist);
  }

  void _emit(List<DownloadedEpisode> next, {required bool persist}) {
    state = DownloadsState(items: next);
    if (persist) {
      unawaited(_store.saveAll(next));
    }
  }
}

final downloadsProvider = NotifierProvider<DownloadsNotifier, DownloadsState>(
  DownloadsNotifier.new,
);
