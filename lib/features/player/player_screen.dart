import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/network/api_exception.dart';
import '../../core/storage/download_store.dart';
import '../../core/storage/local_library_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/widgets/episode_list_tile.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';
import '../../data/providers/download_provider.dart';
import '../../data/providers/mini_player_provider.dart';
import 'native_video_player.dart';

/// Fetches episode streaming details, mirrors, downloads, and episode navigation.
final episodeDetailProvider =
    FutureProvider.autoDispose.family<EpisodeDetail, String>((ref, episodeId) {
  return ref.watch(animeRepositoryProvider).getEpisodeDetail(episodeId);
});

/// Fetches skip-times (OP/ED) for an episode softly.
final episodeSkipTimesProvider =
    FutureProvider.autoDispose.family<EpisodeSkipTimes?, String>((ref, episodeId) {
  return ref.watch(animeRepositoryProvider).getEpisodeSkipTimes(episodeId);
});

/// Returns `true` if a main-frame WebView navigation to [targetUri] is permitted
/// for the current [activeEmbedUri].
bool isAllowedEmbedMainFrameNavigation(Uri? targetUri, Uri? activeEmbedUri) {
  if (targetUri == null) return false;

  final raw = targetUri.toString().trim().toLowerCase();
  if (raw == 'about:blank' || targetUri.scheme == 'about') {
    return true;
  }

  if (targetUri.scheme != 'http' && targetUri.scheme != 'https') {
    return false;
  }

  final targetHost = targetUri.host.toLowerCase();
  if (targetHost.isEmpty) return false;

  if (activeEmbedUri == null || activeEmbedUri.host.isEmpty) {
    return true;
  }

  final activeHost = activeEmbedUri.host.toLowerCase();
  final baseActiveHost =
      activeHost.startsWith('www.') ? activeHost.substring(4) : activeHost;

  return targetHost == activeHost ||
      targetHost == baseActiveHost ||
      targetHost.endsWith('.$activeHost') ||
      targetHost.endsWith('.$baseActiveHost');
}

/// Returns `true` if [rawUrl] points directly to a video media stream/file.
bool isDirectVideoUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return false;

  final path = uri.path.toLowerCase();
  const videoExtensions = <String>['.mp4', '.webm', '.m3u8', '.mov', '.mkv'];
  if (videoExtensions.any(path.endsWith)) {
    return true;
  }

  final host = uri.host.toLowerCase();
  final isPixeldrain =
      host == 'pixeldrain.com' || host.endsWith('.pixeldrain.com');
  return isPixeldrain && path.startsWith('/api/file/');
}

/// Wraps a direct video URL in a minimal dark full-bleed HTML5 `<video>` page.
String buildDirectVideoHtml(String videoUrl) {
  final escapedUrl =
      const HtmlEscape(HtmlEscapeMode.attribute).convert(videoUrl.trim());
  return '<!DOCTYPE html>'
      '<html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">'
      '<style>'
      'html,body{margin:0;padding:0;background:#000;width:100vw;height:100vh;overflow:hidden;}'
      'video{width:100%;height:100%;object-fit:contain;background:#000;}'
      '</style></head>'
      '<body>'
      '<video id="player" controls autoplay playsinline preload="metadata" '
      'controlsList="nodownload" src="$escapedUrl"></video>'
      '</body></html>';
}

const List<String> _kDownloadResolutions = <String>[
  '360p',
  '480p',
  '720p',
  '1080p',
];

/// Video player screen supporting:
/// - Online streaming (native ExoPlayer + WebView fallback)
/// - Offline local-file playback (in-app downloads)
/// - In-place episode switching (preserves fullscreen landscape orientation)
/// - Seamless mini-player minimize & restore
/// - Compact Server 1/2/3 & Resolution selector (no "Default" button)
/// - Skip Intro / Outro + progress persistence
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.episodeId,
    this.animeId,
    this.animeTitle,
    this.poster,
    this.localFilePath,
    this.offlinePlaylist,
    this.existingController,
    this.startFullscreen = false,
  });

  final String episodeId;
  final String? animeId;
  final String? animeTitle;
  final String? poster;
  final String? localFilePath;
  final List<Map<String, String>>? offlinePlaylist;
  final VideoPlayerController? existingController;
  final bool startFullscreen;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with WidgetsBindingObserver {
  final GlobalKey _serverSectionKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();
  final NativeVideoPlayerHandle _playerHandle = NativeVideoPlayerHandle();

  InAppWebViewController? _webViewController;
  VideoPlayerController? _restoredController;

  late String _currentEpisodeId;
  String? _currentLocalFilePath;
  String? _activeStreamUrl;
  String? _selectedQualityTitle;
  int _selectedServerIndex = 0;
  String _activeServerLabel = '720p • Server 1';
  String? _loadingServerId;
  String? _webViewError;
  String? _historyRecordedForEpisodeId;
  String? _initializedForEpisodeId;

  bool _isFullscreen = false;
  bool _isScreenLocked = false;
  bool _isWebViewLoading = true;
  bool _highlightServers = false;
  bool _restoringOrientationForMinimize = false;
  Duration _lastPlaybackPosition = Duration.zero;

  Timer? _highlightTimer;

  static const String _pauseMediaJs = '''
(function() {
  try {
    var media = document.querySelectorAll('video, audio');
    for (var i = 0; i < media.length; i++) {
      media[i].pause();
    }
  } catch (e) {}
})();
''';

  static const String _exitFullscreenJs = '''
(function() {
  try {
    if (document.fullscreenElement && document.exitFullscreen) {
      document.exitFullscreen();
    } else if (document.webkitFullscreenElement && document.webkitExitFullscreen) {
      document.webkitExitFullscreen();
    }
  } catch (e) {}
})();
''';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentEpisodeId = widget.episodeId;
    _currentLocalFilePath = widget.localFilePath;

    // Reclaim live controller passed from MiniPlayerBar.onExpand.
    _restoredController = widget.existingController;

    // If a different episode was tapped, close any stale mini-player session after frame.
    if (_restoredController == null && ref.read(miniPlayerProvider) != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(miniPlayerProvider.notifier).close();
      });
    }

    if (widget.startFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isFullscreen) {
          unawaited(_enterFullscreen());
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _webViewController;
    if (controller == null) return;

    // Do NOT pause on `inactive` (notification shade / volume popup).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_pauseWebViewPlayback(controller));
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_resumeWebView(controller));
    }
  }

  Future<void> _pauseWebViewPlayback(InAppWebViewController controller) async {
    try {
      await controller.evaluateJavascript(source: _pauseMediaJs);
    } catch (_) {}
    try {
      await controller.pause();
    } catch (_) {}
    try {
      await controller.pauseTimers();
    } catch (_) {}
  }

  Future<void> _resumeWebView(InAppWebViewController controller) async {
    try {
      await controller.resumeTimers();
    } catch (_) {}
    try {
      await controller.resume();
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _highlightTimer?.cancel();
    _scrollController.dispose();

    final controller = _webViewController;
    _webViewController = null;
    if (controller != null) {
      unawaited(_stopWebViewOnDispose(controller));
    }

    if (!_restoringOrientationForMinimize) {
      unawaited(_restorePortraitSystemUi());
    }
    super.dispose();
  }

  Future<void> _stopWebViewOnDispose(InAppWebViewController controller) async {
    try {
      await controller.evaluateJavascript(source: _pauseMediaJs);
    } catch (_) {}
    try {
      await controller.stopLoading();
    } catch (_) {}
    try {
      await controller.loadUrl(
        urlRequest: URLRequest(url: WebUri('about:blank')),
      );
    } catch (_) {}
  }

  Future<void> _enterFullscreen() async {
    if (!mounted) return;
    setState(() {
      _isFullscreen = true;
    });
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _exitFullscreen({bool notifyWebView = false}) async {
    if (notifyWebView) {
      try {
        await _webViewController?.evaluateJavascript(source: _exitFullscreenJs);
      } catch (_) {}
    }
    await _restorePortraitSystemUi();
    if (!mounted) return;
    if (_isFullscreen) {
      setState(() {
        _isFullscreen = false;
      });
    }
  }

  Future<void> _restorePortraitSystemUi() async {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  /// Resolves the initial default resolution & Server 1 without a "Default" button.
  void _syncInitialEpisodeState(EpisodeDetail detail) {
    if (_initializedForEpisodeId != detail.episodeId) {
      _initializedForEpisodeId = detail.episodeId;
      final preferredReso =
          ref.read(appSettingsProvider).defaultStreamResolution;
      final group = detail.findBestQualityGroup(preferredReso);
      if (group != null && group.serverList.isNotEmpty) {
        _selectedQualityTitle = group.title;
        _selectedServerIndex = 0;
        _activeStreamUrl = group.serverList.first.serverId;
        _activeServerLabel = '${group.title} • ${group.serverList.first.title}';
      } else {
        _selectedQualityTitle = detail.defaultQualityTitle;
        _selectedServerIndex = detail.defaultServerIndex;
        _activeStreamUrl = detail.defaultStreamingUrl;
        _activeServerLabel =
            '${detail.defaultQualityTitle ?? 'Auto'} • Server 1';
      }

      // Restore last saved watch position for this episode if not finished.
      final savedProgress = ref.read(episodeProgressProvider)[detail.episodeId];
      if (_restoredController == null &&
          savedProgress != null &&
          !savedProgress.isWatched &&
          savedProgress.positionMs > 5000) {
        _lastPlaybackPosition = Duration(milliseconds: savedProgress.positionMs);
      }
    }

    if (_historyRecordedForEpisodeId != detail.episodeId) {
      _historyRecordedForEpisodeId = detail.episodeId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          ref.read(watchHistoryProvider.notifier).record(
                WatchHistoryItem(
                  episodeId: detail.episodeId,
                  episodeTitle: detail.normalizedLabel,
                  animeId: _resolvedAnimeId(detail),
                  animeTitle: _resolvedAnimeTitle(detail),
                  poster: widget.poster ?? '',
                  contentType: detail.contentType.key,
                  watchedAt: DateTime.now(),
                ),
              ),
        );
      });
    }
  }

  void _recordOfflineHistory(DownloadedEpisode dl) {
    if (_historyRecordedForEpisodeId == dl.episodeId) return;
    _historyRecordedForEpisodeId = dl.episodeId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(watchHistoryProvider.notifier).record(
              WatchHistoryItem(
                episodeId: dl.episodeId,
                episodeTitle: dl.episodeLabel,
                animeId: dl.animeId,
                animeTitle: dl.animeTitle,
                poster: dl.animePoster,
                contentType: dl.contentType,
                watchedAt: DateTime.now(),
              ),
            ),
      );
    });
  }

  String _resolvedAnimeId(EpisodeDetail detail) {
    final passed = widget.animeId?.trim();
    if (passed != null && passed.isNotEmpty) return passed;
    return detail.animeId.trim();
  }

  String _resolvedAnimeTitle(EpisodeDetail detail) {
    final passed = widget.animeTitle?.trim();
    if (passed != null && passed.isNotEmpty) return passed;
    return detail.title.trim();
  }

  /// Switches episode IN PLACE so fullscreen landscape orientation is preserved!
  void _switchEpisodeInPlace(String targetEpisodeId, {String? localFilePath}) {
    if (targetEpisodeId == _currentEpisodeId) return;
    final dl = ref.read(downloadsProvider).byEpisodeId[targetEpisodeId];
    final resolvedLocal = localFilePath ??
        ((dl != null && dl.isCompleted && File(dl.localFilePath).existsSync())
            ? dl.localFilePath
            : null);

    setState(() {
      _currentEpisodeId = targetEpisodeId;
      _currentLocalFilePath = resolvedLocal;
      _restoredController = null;
      _activeStreamUrl = null;
      _selectedQualityTitle = null;
      _selectedServerIndex = 0;
      _loadingServerId = null;
      _webViewError = null;
      _isWebViewLoading = true;
      _isScreenLocked = false;
      _lastPlaybackPosition = Duration.zero;
      _initializedForEpisodeId = null;
      _historyRecordedForEpisodeId = null;
    });
  }

  Future<void> _minimizeAndOpenDetail({
    required String animeId,
    required String animeTitle,
    required String episodeLabel,
    required String streamUrl,
    required bool isLocalFile,
  }) async {
    final controller = _playerHandle.detachController();
    if (controller != null && controller.value.isInitialized) {
      ref.read(miniPlayerProvider.notifier).minimize(
            MiniPlayerSession(
              episodeId: _currentEpisodeId,
              animeId: animeId,
              animeTitle: animeTitle,
              episodeLabel: episodeLabel,
              poster: widget.poster ?? '',
              streamUrl: streamUrl,
              isLocalFile: isLocalFile,
              activeServerLabel: _activeServerLabel,
              controller: controller,
            ),
          );
    }

    _restoringOrientationForMinimize = true;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await _restorePortraitSystemUi();
    if (!mounted) return;
    context.pushReplacement('/anime/$animeId');
  }

  Future<void> _loadStreamUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;

    setState(() {
      _activeStreamUrl = trimmed;
      _webViewError = null;
      _isWebViewLoading = !isDirectVideoUrl(trimmed);
    });

    final controller = _webViewController;
    if (controller == null || isDirectVideoUrl(trimmed)) return;

    await controller.loadUrl(
      urlRequest: URLRequest(
        url: WebUri(trimmed),
        headers: const <String, String>{'Referer': ''},
      ),
    );
  }

  Future<void> _selectResolutionAndServer({
    required ServerQualityGroup group,
    required int serverIndex,
  }) async {
    if (_loadingServerId != null || group.serverList.isEmpty) return;
    final safeIndex = serverIndex.clamp(0, group.serverList.length - 1);
    final mirror = group.serverList[safeIndex];

    setState(() {
      _loadingServerId = mirror.serverId;
    });

    try {
      final resolvedUrl =
          await ref.read(animeRepositoryProvider).getServerUrl(mirror.serverId);
      if (!mounted) return;
      setState(() {
        _selectedQualityTitle = group.title;
        _selectedServerIndex = safeIndex;
        _activeServerLabel = '${group.title} • ${mirror.title}';
        _loadingServerId = null;
      });
      await _loadStreamUrl(resolvedUrl);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingServerId = null;
      });
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat ${mirror.title}. Coba server lain.';
      _showSnackBar(message);
    }
  }

  Future<void> _reloadCurrentStream() async {
    final currentUrl = _activeStreamUrl;
    if (currentUrl == null || currentUrl.isEmpty) return;
    await _loadStreamUrl(currentUrl);
  }

  void _scrollToServers() {
    final targetContext = _serverSectionKey.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }

    _highlightTimer?.cancel();
    setState(() => _highlightServers = true);
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() => _highlightServers = false);
    });
  }

  Future<void> _promptDownload(EpisodeDetail detail) async {
    final defaultReso = ref.read(appSettingsProvider).defaultDownloadResolution;
    final available = detail.downloadQualities.isNotEmpty
        ? detail.downloadQualities.map((e) => e.title).toList(growable: false)
        : _kDownloadResolutions;

    final chosenReso = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: const BoxDecoration(
                      color: AppColors.borderStrong,
                      borderRadius: AppRadii.borderSm,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.download_rounded,
                      color: AppColors.accentText,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Download ${detail.normalizedLabel}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Server tercepat dipilih otomatis. File disimpan di dalam aplikasi.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: available.map((reso) {
                    final isDefault = reso == defaultReso;
                    return FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isDefault ? AppColors.accent : AppColors.elevated,
                        foregroundColor: isDefault
                            ? AppColors.onAccent
                            : AppColors.textPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      onPressed: () => Navigator.pop(sheetCtx, reso),
                      child: Text(reso),
                    );
                  }).toList(growable: false),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (chosenReso == null || !mounted) return;
    final group = detail.findBestDownloadGroup(chosenReso);
    final errorMsg = await ref.read(downloadsProvider.notifier).enqueueEpisode(
          DownloadRequest(
            episodeId: detail.episodeId,
            animeId: _resolvedAnimeId(detail),
            animeTitle: _resolvedAnimeTitle(detail),
            animePoster: widget.poster ?? '',
            contentType: detail.contentType.key,
            episodeLabel: detail.normalizedLabel,
            episodeNumber:
                extractEpisodeNumber(detail.normalizedLabel, detail.episodeId),
            resolution: group?.title ?? chosenReso,
            directDownloadUrls:
                group?.urls.map((m) => m.url).toList(growable: false),
          ),
        );

    if (!mounted) return;
    if (errorMsg != null) {
      _showSnackBar(errorMsg);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(
              'Mengunduh ${detail.normalizedLabel} (${group?.title ?? chosenReso})',
            ),
            action: SnackBarAction(
              label: 'Antrean',
              onPressed: () => context.push('/downloads/queue'),
            ),
          ),
        );
    }
  }

  void _showServerPickerSheet(EpisodeDetail detail) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) {
        return _ServerPickerBottomSheet(
          qualities: detail.serverQualities,
          selectedQualityTitle: _selectedQualityTitle,
          selectedServerIndex: _selectedServerIndex,
          onSelect: (group, serverIndex) {
            Navigator.of(sheetContext).pop();
            unawaited(
              _selectResolutionAndServer(
                group: group,
                serverIndex: serverIndex,
              ),
            );
          },
        );
      },
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
      );
  }

  String _friendlyErrorMessage(Object error) {
    if (error is AppApiException) return error.userMessage;
    return 'Gagal memuat episode. Silakan coba lagi.';
  }

  @override
  Widget build(BuildContext context) {
    // Prefer offline local file playback if this episode is already downloaded.
    final downloaded = ref.watch(
      downloadsProvider.select((s) => s.byEpisodeId[_currentEpisodeId]),
    );
    final localPath = _currentLocalFilePath ??
        ((downloaded != null &&
                downloaded.isCompleted &&
                File(downloaded.localFilePath).existsSync())
            ? downloaded.localFilePath
            : null);

    if (localPath != null && localPath.isNotEmpty) {
      return _buildOfflinePlayer(context, localPath, downloaded);
    }

    final episodeAsync = ref.watch(episodeDetailProvider(_currentEpisodeId));
    final skipTimes =
        ref.watch(episodeSkipTimesProvider(_currentEpisodeId)).value;
    final settings = ref.watch(appSettingsProvider);

    return PopScope(
      canPop: !_isFullscreen && !_isScreenLocked,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _isScreenLocked) return;
        if (_isFullscreen) {
          final currentUrl = _activeStreamUrl ?? '';
          unawaited(
            _exitFullscreen(notifyWebView: !isDirectVideoUrl(currentUrl)),
          );
        }
      },
      child: episodeAsync.when(
        loading: () => const _PlayerLoadingSkeleton(),
        error: (error, _) => Scaffold(
          backgroundColor: AppColors.canvas,
          appBar: AppBar(title: const Text('Pemutar Video')),
          body: AppErrorView(
            title: 'Gagal Memuat Episode',
            message: _friendlyErrorMessage(error),
            onRetry: () =>
                ref.invalidate(episodeDetailProvider(_currentEpisodeId)),
          ),
        ),
        data: (detail) {
          _syncInitialEpisodeState(detail);
          final resolvedAnimeId = _resolvedAnimeId(detail);

          return Scaffold(
            backgroundColor: _isFullscreen ? Colors.black : AppColors.canvas,
            appBar: _isFullscreen
                ? null
                : AppBar(
                    title: Text(
                      detail.normalizedLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
            body: SafeArea(
              top: !_isFullscreen,
              bottom: !_isFullscreen,
              left: !_isFullscreen,
              right: !_isFullscreen,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final videoHeight = _isFullscreen
                      ? constraints.maxHeight
                      : constraints.maxWidth * 9 / 16;

                  return Column(
                    children: [
                      SizedBox(
                        key: const ValueKey<String>('player_webview_box'),
                        width: constraints.maxWidth,
                        height: videoHeight,
                        child: _buildPlayerArea(detail, skipTimes, settings),
                      ),
                      if (!_isFullscreen)
                        Expanded(
                          child: _buildControlsArea(
                            context: context,
                            detail: detail,
                            resolvedAnimeId: resolvedAnimeId,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildOfflinePlayer(
    BuildContext context,
    String localPath,
    DownloadedEpisode? dl,
  ) {
    final settings = ref.watch(appSettingsProvider);
    final playlist = widget.offlinePlaylist ??
        (dl != null
            ? ref
                .read(downloadsProvider)
                .completedEpisodesForAnime(dl.animeId)
                .map(
                  (e) => <String, String>{
                    'episodeId': e.episodeId,
                    'episodeLabel': e.episodeLabel,
                    'localFilePath': e.localFilePath,
                    'animeId': e.animeId,
                    'animeTitle': e.animeTitle,
                  },
                )
                .toList(growable: false)
            : const <Map<String, String>>[]);

    final currentIdx =
        playlist.indexWhere((e) => e['episodeId'] == _currentEpisodeId);
    final prev = currentIdx > 0 ? playlist[currentIdx - 1] : null;
    final next = (currentIdx >= 0 && currentIdx + 1 < playlist.length)
        ? playlist[currentIdx + 1]
        : null;

    final episodeLabel = dl?.episodeLabel ??
        (currentIdx >= 0 ? playlist[currentIdx]['episodeLabel'] : null) ??
        'Episode Offline';
    final animeId = dl?.animeId ?? widget.animeId ?? '';
    final animeTitle = dl?.animeTitle ?? widget.animeTitle ?? '';

    if (dl != null) _recordOfflineHistory(dl);

    final savedProgress = ref.read(episodeProgressProvider)[_currentEpisodeId];
    final startPos = _lastPlaybackPosition > Duration.zero
        ? _lastPlaybackPosition
        : ((_restoredController == null &&
                savedProgress != null &&
                !savedProgress.isWatched &&
                savedProgress.positionMs > 5000)
            ? Duration(milliseconds: savedProgress.positionMs)
            : Duration.zero);

    return PopScope(
      canPop: !_isFullscreen && !_isScreenLocked,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _isScreenLocked) return;
        if (_isFullscreen) unawaited(_exitFullscreen());
      },
      child: Scaffold(
        backgroundColor: _isFullscreen ? Colors.black : AppColors.canvas,
        appBar: _isFullscreen
            ? null
            : AppBar(
                title: Text(
                  episodeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        body: SafeArea(
          top: !_isFullscreen,
          bottom: !_isFullscreen,
          left: !_isFullscreen,
          right: !_isFullscreen,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final videoHeight = _isFullscreen
                  ? constraints.maxHeight
                  : constraints.maxWidth * 9 / 16;

              return Column(
                children: [
                  SizedBox(
                    width: constraints.maxWidth,
                    height: videoHeight,
                    child: NativeVideoPlayer(
                      streamUrl: localPath,
                      isLocalFile: true,
                      existingController: _restoredController,
                      handle: _playerHandle,
                      settings: settings,
                      animeTitle: animeTitle,
                      episodeLabel: episodeLabel,
                      activeServerLabel: 'Offline',
                      isFullscreen: _isFullscreen,
                      hasPrevEpisode: prev != null,
                      hasNextEpisode: next != null,
                      initialPosition: startPos,
                      onPositionChanged: (pos) => _lastPlaybackPosition = pos,
                      onProgressReport: (pos, dur, reachedOutro) {
                        unawaited(
                          ref
                              .read(episodeProgressProvider.notifier)
                              .recordProgress(
                                episodeId: _currentEpisodeId,
                                animeId: animeId,
                                position: pos,
                                duration: dur,
                                reachedOutro: reachedOutro,
                              ),
                        );
                      },
                      onToggleFullscreen: () {
                        if (_isFullscreen) {
                          unawaited(_exitFullscreen());
                        } else {
                          unawaited(_enterFullscreen());
                        }
                      },
                      onBack: () {
                        if (_isFullscreen) {
                          unawaited(_exitFullscreen());
                        } else {
                          context.pop();
                        }
                      },
                      onPrevEpisode: prev == null
                          ? null
                          : () => _switchEpisodeInPlace(
                                prev['episodeId']!,
                                localFilePath: prev['localFilePath'],
                              ),
                      onNextEpisode: next == null
                          ? null
                          : () => _switchEpisodeInPlace(
                                next['episodeId']!,
                                localFilePath: next['localFilePath'],
                              ),
                      onOpenServerPicker: () {},
                      onLockChanged: (locked) {
                        if (mounted) setState(() => _isScreenLocked = locked);
                      },
                    ),
                  ),
                  if (!_isFullscreen)
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              animeTitle.isNotEmpty
                                  ? '$animeTitle — $episodeLabel'
                                  : episodeLabel,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(
                                  Icons.offline_pin_rounded,
                                  size: 16,
                                  color: Color(0xFF4CAF50),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    dl != null
                                        ? 'Diputar offline (${dl.resolution} • ${formatBytes(dl.sizeBytes)})'
                                        : 'Diputar offline',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                                if (animeId.isNotEmpty)
                                  TextButton.icon(
                                    onPressed: () => _minimizeAndOpenDetail(
                                      animeId: animeId,
                                      animeTitle: animeTitle,
                                      episodeLabel: episodeLabel,
                                      streamUrl: localPath,
                                      isLocalFile: true,
                                    ),
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: const Icon(
                                      Icons.info_outline_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Detail Anime'),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: prev == null
                                        ? null
                                        : () => _switchEpisodeInPlace(
                                              prev['episodeId']!,
                                              localFilePath:
                                                  prev['localFilePath'],
                                            ),
                                    icon: const Icon(
                                      Icons.skip_previous_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Sebelumnya'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: next == null
                                        ? null
                                        : () => _switchEpisodeInPlace(
                                              next['episodeId']!,
                                              localFilePath:
                                                  next['localFilePath'],
                                            ),
                                    icon: const Icon(
                                      Icons.skip_next_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Berikutnya'),
                                  ),
                                ),
                              ],
                            ),
                            if (playlist.isNotEmpty) ...[
                              const SizedBox(height: 20),
                              Text(
                                'Episode Offline Tersedia',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 10),
                              for (final ep in playlist) ...[
                                EpisodeListTile(
                                  episode: EpisodeItem(
                                    episodeId: ep['episodeId'] ?? '',
                                    title: ep['episodeLabel'] ?? 'Episode',
                                  ),
                                  isHighlighted:
                                      ep['episodeId'] == _currentEpisodeId,
                                  highlightBadgeLabel:
                                      ep['episodeId'] == _currentEpisodeId
                                          ? 'Sedang diputar'
                                          : null,
                                  showDownloadControl: false,
                                  onTap: ep['episodeId'] == _currentEpisodeId
                                      ? null
                                      : () => _switchEpisodeInPlace(
                                            ep['episodeId']!,
                                            localFilePath: ep['localFilePath'],
                                          ),
                                ),
                                const SizedBox(height: 8),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerArea(
    EpisodeDetail detail,
    EpisodeSkipTimes? skipTimes,
    AppSettings settings,
  ) {
    final streamUrl = _activeStreamUrl ?? detail.defaultStreamingUrl;

    if (streamUrl.trim().isEmpty) {
      return _PlayerErrorOverlay(
        message: 'Stream tidak tersedia. Silakan pilih server lain.',
        onReload: null,
        onChooseServer: () => _isFullscreen
            ? _showServerPickerSheet(detail)
            : _scrollToServers(),
      );
    }

    if (isDirectVideoUrl(streamUrl)) {
      return NativeVideoPlayer(
        streamUrl: streamUrl,
        existingController: _restoredController,
        handle: _playerHandle,
        skipTimes: skipTimes,
        settings: settings,
        animeTitle: _resolvedAnimeTitle(detail),
        episodeLabel: detail.normalizedLabel,
        activeServerLabel: _activeServerLabel,
        isFullscreen: _isFullscreen,
        hasPrevEpisode: detail.hasPrevEpisode && detail.prevEpisode != null,
        hasNextEpisode: detail.hasNextEpisode && detail.nextEpisode != null,
        initialPosition: _lastPlaybackPosition,
        onPositionChanged: (pos) => _lastPlaybackPosition = pos,
        onProgressReport: (pos, dur, reachedOutro) {
          unawaited(
            ref.read(episodeProgressProvider.notifier).recordProgress(
                  episodeId: detail.episodeId,
                  animeId: _resolvedAnimeId(detail),
                  position: pos,
                  duration: dur,
                  reachedOutro: reachedOutro,
                ),
          );
        },
        onToggleFullscreen: () {
          if (_isFullscreen) {
            unawaited(_exitFullscreen());
          } else {
            unawaited(_enterFullscreen());
          }
        },
        onBack: () {
          if (_isFullscreen) {
            unawaited(_exitFullscreen());
          } else {
            context.pop();
          }
        },
        onPrevEpisode: detail.hasPrevEpisode && detail.prevEpisode != null
            ? () => _switchEpisodeInPlace(detail.prevEpisode!.episodeId)
            : null,
        onNextEpisode: detail.hasNextEpisode && detail.nextEpisode != null
            ? () => _switchEpisodeInPlace(detail.nextEpisode!.episodeId)
            : null,
        onOpenServerPicker: () => _showServerPickerSheet(detail),
        onLockChanged: (locked) {
          if (!mounted) return;
          setState(() => _isScreenLocked = locked);
        },
      );
    }

    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          InAppWebView(
            initialUrlRequest: URLRequest(
              url: WebUri(streamUrl),
              headers: const <String, String>{'Referer': ''},
            ),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              domStorageEnabled: true,
              mediaPlaybackRequiresUserGesture: false,
              supportMultipleWindows: false,
              javaScriptCanOpenWindowsAutomatically: false,
              useShouldOverrideUrlLoading: true,
              allowsInlineMediaPlayback: true,
              transparentBackground: true,
            ),
            onWebViewCreated: (controller) {
              _webViewController = controller;
            },
            onLoadStart: (controller, url) {
              if (!mounted) return;
              setState(() {
                _isWebViewLoading = true;
                _webViewError = null;
              });
            },
            onLoadStop: (controller, url) {
              if (!mounted) return;
              setState(() => _isWebViewLoading = false);
            },
            onEnterFullscreen: (controller) {
              unawaited(_enterFullscreen());
            },
            onExitFullscreen: (controller) {
              unawaited(_exitFullscreen());
            },
            shouldOverrideUrlLoading: (controller, navigationAction) async {
              final targetUri = navigationAction.request.url;
              if (!navigationAction.isForMainFrame) {
                if (targetUri != null &&
                    targetUri.scheme != 'http' &&
                    targetUri.scheme != 'https' &&
                    targetUri.scheme != 'about') {
                  return NavigationActionPolicy.CANCEL;
                }
                return NavigationActionPolicy.ALLOW;
              }
              final activeUri = Uri.tryParse(_activeStreamUrl ?? streamUrl);
              if (isAllowedEmbedMainFrameNavigation(targetUri, activeUri)) {
                return NavigationActionPolicy.ALLOW;
              }
              return NavigationActionPolicy.CANCEL;
            },
            onReceivedError: (controller, request, error) {
              if (!(request.isForMainFrame ?? true)) return;
              if (error.type == WebResourceErrorType.CANCELLED) return;
              if (!mounted) return;
              setState(() {
                _isWebViewLoading = false;
                _webViewError =
                    'Video gagal dimuat dari server ini. Coba muat ulang atau ganti server.';
              });
            },
          ),
          if (_isWebViewLoading && _webViewError == null)
            const IgnorePointer(
              child: ColoredBox(
                color: Color(0x66000000),
                child: Center(
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
          if (_webViewError != null)
            _PlayerErrorOverlay(
              message: _webViewError!,
              onReload: _reloadCurrentStream,
              onChooseServer: _scrollToServers,
            ),
        ],
      ),
    );
  }

  Widget _buildControlsArea({
    required BuildContext context,
    required EpisodeDetail detail,
    required String resolvedAnimeId,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final currentDownload = ref.watch(
      downloadsProvider.select((s) => s.byEpisodeId[detail.episodeId]),
    );
    final isDownloaded = currentDownload?.isCompleted ?? false;
    final isDownloading = currentDownload?.isActive ?? false;

    final activeGroup = detail.serverQualities.firstWhere(
      (g) => g.title == _selectedQualityTitle,
      orElse: () => detail.serverQualities.isNotEmpty
          ? detail.serverQualities.first
          : const ServerQualityGroup(title: '', serverList: []),
    );

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            detail.title.isNotEmpty ? detail.title : detail.normalizedLabel,
            style: textTheme.titleLarge?.copyWith(height: 1.25),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (detail.releaseTime != null &&
                  detail.releaseTime!.trim().isNotEmpty) ...[
                const Icon(
                  Icons.schedule_rounded,
                  size: 14,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    detail.releaseTime!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall,
                  ),
                ),
              ] else
                const Spacer(),
              if (resolvedAnimeId.isNotEmpty)
                TextButton.icon(
                  onPressed: () => _minimizeAndOpenDetail(
                    animeId: resolvedAnimeId,
                    animeTitle: _resolvedAnimeTitle(detail),
                    episodeLabel: detail.normalizedLabel,
                    streamUrl: _activeStreamUrl ?? detail.defaultStreamingUrl,
                    isLocalFile: false,
                  ),
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.info_outline_rounded, size: 16),
                  label: const Text('Detail Anime'),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Prev / Next / Download in one clean row (NO Browser buttons).
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: detail.hasPrevEpisode && detail.prevEpisode != null
                      ? () => _switchEpisodeInPlace(
                            detail.prevEpisode!.episodeId,
                          )
                      : null,
                  icon: const Icon(Icons.skip_previous_rounded, size: 18),
                  label: const Text('Sblm', maxLines: 1),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: detail.hasNextEpisode && detail.nextEpisode != null
                      ? () => _switchEpisodeInPlace(
                            detail.nextEpisode!.episodeId,
                          )
                      : null,
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: const Text('Lanjut', maxLines: 1),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  foregroundColor: isDownloaded
                      ? const Color(0xFF4CAF50)
                      : AppColors.textPrimary,
                ),
                onPressed: isDownloaded || isDownloading
                    ? () => context.push('/downloads/queue')
                    : () => _promptDownload(detail),
                icon: Icon(
                  isDownloaded
                      ? Icons.check_circle_rounded
                      : (isDownloading
                          ? Icons.downloading_rounded
                          : Icons.download_rounded),
                  size: 18,
                ),
                label: Text(
                  isDownloaded
                      ? 'Selesai'
                      : (isDownloading
                          ? '${(currentDownload!.progress * 100).round()}%'
                          : 'Unduh'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Compact Server & Resolution selector (NO "Default" chip).
          if (detail.serverQualities.isNotEmpty)
            AnimatedContainer(
              key: _serverSectionKey,
              duration: const Duration(milliseconds: 220),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: AppRadii.borderMd,
                border: Border.all(
                  color: _highlightServers
                      ? AppColors.accentCue
                      : AppColors.border,
                  width: _highlightServers ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Resolusi',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: detail.serverQualities.map((group) {
                              final selected =
                                  group.title == activeGroup.title;
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: _CompactChip(
                                  label: group.title,
                                  selected: selected,
                                  onTap: () => unawaited(
                                    _selectResolutionAndServer(
                                      group: group,
                                      serverIndex: _selectedServerIndex <
                                              group.serverList.length
                                          ? _selectedServerIndex
                                          : 0,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(growable: false),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        'Server  ',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: List.generate(
                              activeGroup.serverList.length,
                              (index) {
                                final mirror = activeGroup.serverList[index];
                                final selected = index == _selectedServerIndex;
                                final loading =
                                    _loadingServerId == mirror.serverId;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: _CompactChip(
                                    label: mirror.title,
                                    selected: selected,
                                    loading: loading,
                                    onTap: () => unawaited(
                                      _selectResolutionAndServer(
                                        group: activeGroup,
                                        serverIndex: index,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

          if (detail.episodeList.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(
              children: [
                Text('Daftar Episode', style: textTheme.titleMedium),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.elevated,
                    borderRadius: AppRadii.borderSm,
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${detail.episodeList.length}',
                    style: textTheme.labelSmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: detail.episodeList.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final ep = detail.episodeList[index];
                final isCurrent = ep.episodeId == _currentEpisodeId;
                return EpisodeListTile(
                  episode: ep,
                  isHighlighted: isCurrent,
                  highlightBadgeLabel: isCurrent ? 'Sedang diputar' : null,
                  showDownloadControl: true,
                  onTap: isCurrent
                      ? null
                      : () => _switchEpisodeInPlace(ep.episodeId),
                  onDownloadTap: () => unawaited(
                    ref.read(downloadsProvider.notifier).enqueueEpisode(
                          DownloadRequest(
                            episodeId: ep.episodeId,
                            animeId: resolvedAnimeId,
                            animeTitle: _resolvedAnimeTitle(detail),
                            animePoster: widget.poster ?? '',
                            contentType: detail.contentType.key,
                            episodeLabel: ep.normalizedLabel,
                            episodeNumber:
                                extractEpisodeNumber(ep.title, ep.episodeId),
                            resolution: ref
                                .read(appSettingsProvider)
                                .defaultDownloadResolution,
                          ),
                        ),
                  ),
                  onCancelDownloadTap: () => unawaited(
                    ref.read(downloadsProvider.notifier).cancel(ep.episodeId),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _CompactChip extends StatelessWidget {
  const _CompactChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.loading = false,
  });

  final String label;
  final bool selected;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accent : AppColors.elevated,
      borderRadius: AppRadii.borderSm,
      child: InkWell(
        onTap: loading ? null : onTap,
        borderRadius: AppRadii.borderSm,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: AppRadii.borderSm,
            border: Border.all(
              color: selected ? AppColors.accentCue : AppColors.borderStrong,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading) ...[
                const SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: AppColors.onAccent,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color:
                          selected ? AppColors.onAccent : AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerErrorOverlay extends StatelessWidget {
  const _PlayerErrorOverlay({
    required this.message,
    required this.onReload,
    required this.onChooseServer,
  });

  final String message;
  final VoidCallback? onReload;
  final VoidCallback onChooseServer;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xEE111113),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppColors.accentText,
            size: 28,
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onReload != null)
                FilledButton.icon(
                  onPressed: onReload,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Muat Ulang'),
                ),
              OutlinedButton.icon(
                onPressed: onChooseServer,
                icon: const Icon(Icons.dns_outlined, size: 16),
                label: const Text('Pilih Server Lain'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServerPickerBottomSheet extends StatefulWidget {
  const _ServerPickerBottomSheet({
    required this.qualities,
    required this.selectedQualityTitle,
    required this.selectedServerIndex,
    required this.onSelect,
  });

  final List<ServerQualityGroup> qualities;
  final String? selectedQualityTitle;
  final int selectedServerIndex;
  final void Function(ServerQualityGroup group, int serverIndex) onSelect;

  @override
  State<_ServerPickerBottomSheet> createState() =>
      _ServerPickerBottomSheetState();
}

class _ServerPickerBottomSheetState extends State<_ServerPickerBottomSheet> {
  late String _activeQualityTitle;

  @override
  void initState() {
    super.initState();
    _activeQualityTitle = widget.selectedQualityTitle ??
        (widget.qualities.isNotEmpty ? widget.qualities.first.title : '');
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final activeGroup = widget.qualities.firstWhere(
      (g) => g.title == _activeQualityTitle,
      orElse: () => widget.qualities.isNotEmpty
          ? widget.qualities.first
          : const ServerQualityGroup(title: '', serverList: []),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: const BoxDecoration(
                  color: AppColors.borderStrong,
                  borderRadius: AppRadii.borderSm,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.tune_rounded, color: AppColors.accentText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Resolusi & Server',
                    style: textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Resolusi',
              style: textTheme.labelSmall?.copyWith(color: AppColors.textMuted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: widget.qualities.map((group) {
                return _CompactChip(
                  label: group.title,
                  selected: group.title == activeGroup.title,
                  onTap: () => setState(() => _activeQualityTitle = group.title),
                );
              }).toList(growable: false),
            ),
            const SizedBox(height: 14),
            Text(
              'Server',
              style: textTheme.labelSmall?.copyWith(color: AppColors.textMuted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(activeGroup.serverList.length, (idx) {
                final mirror = activeGroup.serverList[idx];
                final isSelected =
                    activeGroup.title == widget.selectedQualityTitle &&
                        idx == widget.selectedServerIndex;
                return _CompactChip(
                  label: mirror.title,
                  selected: isSelected,
                  onTap: () => widget.onSelect(activeGroup, idx),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerLoadingSkeleton extends StatelessWidget {
  const _PlayerLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Pemutar Video')),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AspectRatio(
              aspectRatio: 16 / 9,
              child: SkeletonBox(borderRadius: BorderRadius.zero),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  SkeletonBox(height: 22, width: 240),
                  SizedBox(height: 12),
                  SkeletonBox(height: 40, width: double.infinity),
                  SizedBox(height: 12),
                  SkeletonBox(height: 76, width: double.infinity),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
