import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/network/animeverse_client.dart';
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
  int _activeWorkers = 0;

  DownloadStore get _store => ref.read(downloadStoreProvider);

  @override
  DownloadsState build() {
    ref.onDispose(() {
      for (final token in _cancelTokens.values) {
        token.cancel('dispose');
      }
      _cancelTokens.clear();
      _dio.close(force: false);
    });
    return DownloadsState(items: _store.loadAll());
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
    _pumpQueue();
    return null;
  }

  /// Cancels an active or queued download and removes its temp file & entry.
  Future<void> cancel(String episodeId) async {
    _queue.remove(episodeId);
    final token = _cancelTokens.remove(episodeId);
    token?.cancel('user_cancelled');
    _prefetchedUrls.remove(episodeId);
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
      _cancelTokens.remove(item.episodeId)?.cancel('deleted');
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
    for (final token in _cancelTokens.values) {
      token.cancel('delete_all');
    }
    _cancelTokens.clear();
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
    while (_activeWorkers < _maxConcurrent && _queue.isNotEmpty) {
      final episodeId = _queue.removeAt(0);
      final record = state.byEpisodeId[episodeId];
      if (record == null || record.status != DownloadStatus.queued) {
        continue;
      }
      _activeWorkers++;
      unawaited(
        _runDownload(episodeId).whenComplete(() {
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
