import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/api_exception.dart';
import '../../core/storage/local_library_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';
import 'native_video_player.dart';

/// Fetches episode streaming details, mirrors, downloads, and episode navigation.
final episodeDetailProvider =
    FutureProvider.autoDispose.family<EpisodeDetail, String>((ref, episodeId) {
  return ref.watch(animeRepositoryProvider).getEpisodeDetail(episodeId);
});

/// Returns `true` if a main-frame WebView navigation to [targetUri] is permitted
/// for the current [activeEmbedUri].
///
/// Allows `about:blank` and HTTP(S) URLs whose host matches or is a subdomain of
/// the active embed host, blocking redirects to foreign ad domains and external
/// app schemes (`intent://`, `market://`, etc.).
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

/// Returns `true` if [rawUrl] points directly to a video media stream/file
/// (e.g. `.mp4`, `.m3u8`, or Pixeldrain `/api/file/...`) rather than an HTML
/// embed page.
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
  final isPixeldrain = host == 'pixeldrain.com' || host.endsWith('.pixeldrain.com');
  return isPixeldrain && path.startsWith('/api/file/');
}

/// Wraps a direct video URL in a minimal dark full-bleed HTML5 `<video>` page
/// for consistent controls and fullscreen behavior inside Android WebView.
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

/// Video player screen with integrated WebView embed, auto-fullscreen landscape,
/// redirect blocker, server/resolution switcher, and external download sheet.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.episodeId,
    this.animeId,
    this.animeTitle,
    this.poster,
    this.startFullscreen = false,
  });

  final String episodeId;
  final String? animeId;
  final String? animeTitle;
  final String? poster;
  final bool startFullscreen;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with WidgetsBindingObserver {
  final GlobalKey _serverSectionKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();

  InAppWebViewController? _webViewController;

  String? _activeStreamUrl;
  String? _selectedServerId; // null represents "Default"
  String _activeServerLabel = 'Default';
  String? _loadingServerId;
  String? _webViewError;
  String? _historyRecordedForEpisodeId;

  bool _isFullscreen = false;
  bool _isScreenLocked = false;
  bool _isWebViewLoading = true;
  bool _highlightServers = false;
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
    if (widget.startFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isFullscreen) {
          unawaited(_enterFullscreen());
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant PlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episodeId != widget.episodeId) {
      _activeStreamUrl = null;
      _selectedServerId = null;
      _activeServerLabel = 'Default';
      _loadingServerId = null;
      _webViewError = null;
      _isWebViewLoading = true;
      _isScreenLocked = false;
      _lastPlaybackPosition = Duration.zero;
      _historyRecordedForEpisodeId = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _webViewController;
    if (controller == null) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_pauseWebViewPlayback(controller));
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_resumeWebView(controller));
    }
  }

  Future<void> _pauseWebViewPlayback(InAppWebViewController controller) async {
    try {
      await controller.evaluateJavascript(source: _pauseMediaJs);
    } catch (_) {
      // Ignore JS errors if page is not ready.
    }
    try {
      await controller.pause();
    } catch (_) {
      // Supported on Android; safely ignore if unavailable.
    }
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

    unawaited(_restorePortraitSystemUi());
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

  void _syncInitialEpisodeState(EpisodeDetail detail) {
    if (_activeStreamUrl == null && detail.defaultStreamingUrl.isNotEmpty) {
      _activeStreamUrl = detail.defaultStreamingUrl;
    }

    if (_historyRecordedForEpisodeId != widget.episodeId) {
      _historyRecordedForEpisodeId = widget.episodeId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final resolvedAnimeId = _resolvedAnimeId(detail);
        final resolvedAnimeTitle = _resolvedAnimeTitle(detail);
        unawaited(
          ref.read(watchHistoryProvider.notifier).record(
                WatchHistoryItem(
                  episodeId: widget.episodeId,
                  episodeTitle: detail.normalizedLabel,
                  animeId: resolvedAnimeId,
                  animeTitle: resolvedAnimeTitle,
                  poster: widget.poster ?? '',
                  watchedAt: DateTime.now(),
                ),
              ),
        );
      });
    }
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

  Map<String, Object?> _routeExtraFor(
    EpisodeDetail detail, {
    bool? startFullscreen,
  }) {
    return <String, Object?>{
      'animeId': _resolvedAnimeId(detail),
      'animeTitle': _resolvedAnimeTitle(detail),
      'poster': widget.poster,
      'startFullscreen': startFullscreen ?? _isFullscreen,
    };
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

  Future<void> _selectDefaultServer(EpisodeDetail detail) async {
    if (_loadingServerId != null) return;
    if (detail.defaultStreamingUrl.trim().isEmpty) {
      _showSnackBar('Server default tidak tersedia.');
      return;
    }

    setState(() {
      _selectedServerId = null;
      _activeServerLabel = 'Default';
    });
    await _loadStreamUrl(detail.defaultStreamingUrl);
  }

  Future<void> _selectMirrorServer(
    ServerMirror mirror, {
    String? qualityLabel,
  }) async {
    if (_loadingServerId != null) return;

    setState(() {
      _loadingServerId = mirror.serverId;
    });

    try {
      final resolvedUrl =
          await ref.read(animeRepositoryProvider).getServerUrl(mirror.serverId);
      if (!mounted) return;
      final label = (qualityLabel != null && qualityLabel.trim().isNotEmpty)
          ? '${qualityLabel.trim()} • ${mirror.title}'
          : mirror.title;
      setState(() {
        _selectedServerId = mirror.serverId;
        _activeServerLabel = label;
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
          : 'Gagal memuat server ${mirror.title}. Coba pilih server lain.';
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
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }

    _highlightTimer?.cancel();
    setState(() {
      _highlightServers = true;
    });
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _highlightServers = false;
      });
    });
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) {
      _showSnackBar('Tautan tidak valid.');
      return;
    }

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showSnackBar('Tidak dapat membuka tautan di browser.');
      }
    } catch (_) {
      if (mounted) {
        _showSnackBar('Tidak dapat membuka tautan di browser.');
      }
    }
  }

  void _showDownloadSheet(EpisodeDetail detail) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) {
        return _DownloadBottomSheet(
          episodeLabel: detail.normalizedLabel,
          qualities: detail.downloadQualities,
          onSelectMirror: (url) {
            Navigator.of(sheetContext).pop();
            unawaited(_openExternalUrl(url));
          },
        );
      },
    );
  }

  void _showServerPickerSheet(EpisodeDetail detail) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) {
        return _ServerPickerBottomSheet(
          qualities: detail.serverQualities,
          selectedServerId: _selectedServerId,
          onSelectDefault: () {
            Navigator.of(sheetContext).pop();
            unawaited(_selectDefaultServer(detail));
          },
          onSelectMirror: (qualityTitle, mirror) {
            Navigator.of(sheetContext).pop();
            unawaited(
              _selectMirrorServer(mirror, qualityLabel: qualityTitle),
            );
          },
        );
      },
    );
  }

  void _navigateToEpisode(EpisodeDetail detail, String targetEpisodeId) {
    if (targetEpisodeId == widget.episodeId) return;
    _lastPlaybackPosition = Duration.zero;
    context.pushReplacement(
      '/watch/$targetEpisodeId',
      extra: _routeExtraFor(detail, startFullscreen: _isFullscreen),
    );
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _friendlyErrorMessage(Object error) {
    if (error is AppApiException) {
      return error.userMessage;
    }
    return 'Gagal memuat episode. Silakan coba lagi.';
  }

  @override
  Widget build(BuildContext context) {
    final episodeAsync = ref.watch(episodeDetailProvider(widget.episodeId));

    return PopScope(
      canPop: !_isFullscreen && !_isScreenLocked,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isScreenLocked) return;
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
                ref.invalidate(episodeDetailProvider(widget.episodeId)),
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
                    actions: [
                      if (_activeStreamUrl != null &&
                          _activeStreamUrl!.isNotEmpty)
                        IconButton(
                          tooltip: 'Buka di Browser',
                          onPressed: () => _openExternalUrl(_activeStreamUrl!),
                          icon: const Icon(Icons.open_in_new_rounded, size: 20),
                        ),
                      const SizedBox(width: 4),
                    ],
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
                        child: _buildPlayerArea(detail),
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

  Widget _buildPlayerArea(EpisodeDetail detail) {
    final streamUrl = _activeStreamUrl ?? detail.defaultStreamingUrl;

    if (streamUrl.trim().isEmpty) {
      return _PlayerErrorOverlay(
        message: 'Stream default tidak tersedia. Silakan pilih server lain.',
        onReload: null,
        onChooseServer: () => _isFullscreen
            ? _showServerPickerSheet(detail)
            : _scrollToServers(),
        onOpenBrowser: null,
      );
    }

    if (isDirectVideoUrl(streamUrl)) {
      return NativeVideoPlayer(
        streamUrl: streamUrl,
        animeTitle: _resolvedAnimeTitle(detail),
        episodeLabel: detail.normalizedLabel,
        activeServerLabel: _activeServerLabel,
        isFullscreen: _isFullscreen,
        hasPrevEpisode: detail.hasPrevEpisode && detail.prevEpisode != null,
        hasNextEpisode: detail.hasNextEpisode && detail.nextEpisode != null,
        initialPosition: _lastPlaybackPosition,
        onPositionChanged: (pos) => _lastPlaybackPosition = pos,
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
            ? () => _navigateToEpisode(detail, detail.prevEpisode!.episodeId)
            : null,
        onNextEpisode: detail.hasNextEpisode && detail.nextEpisode != null
            ? () => _navigateToEpisode(detail, detail.nextEpisode!.episodeId)
            : null,
        onOpenServerPicker: () => _showServerPickerSheet(detail),
        onOpenBrowser: () => _openExternalUrl(streamUrl),
        onLockChanged: (locked) {
          if (!mounted) return;
          setState(() {
            _isScreenLocked = locked;
          });
        },
      );
    }

    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          InAppWebView(
            initialData: isDirectVideoUrl(streamUrl)
                ? InAppWebViewInitialData(
                    data: buildDirectVideoHtml(streamUrl),
                    baseUrl: WebUri(streamUrl),
                    mimeType: 'text/html',
                    encoding: 'utf-8',
                  )
                : null,
            initialUrlRequest: isDirectVideoUrl(streamUrl)
                ? null
                : URLRequest(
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
              setState(() {
                _isWebViewLoading = false;
              });
            },
            onEnterFullscreen: (controller) {
              unawaited(_enterFullscreen());
            },
            onExitFullscreen: (controller) {
              unawaited(_exitFullscreen());
            },
            shouldOverrideUrlLoading: (controller, navigationAction) async {
              final targetUri = navigationAction.request.url;
              final isMainFrame = navigationAction.isForMainFrame;

              if (!isMainFrame) {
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
            onReceivedHttpError: (controller, request, errorResponse) {
              if (!(request.isForMainFrame ?? true)) return;
              final statusCode = errorResponse.statusCode ?? 0;
              if (statusCode < 400) return;
              if (!mounted) return;
              setState(() {
                _isWebViewLoading = false;
                _webViewError =
                    'Server video mengembalikan galat HTTP $statusCode. Coba pilih server lain.';
              });
            },
          ),
          if (_isWebViewLoading && _webViewError == null)
            const IgnorePointer(
              child: ColoredBox(
                color: Color(0x66000000),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      SizedBox(height: 10),
                      Text(
                        'Memuat pemutar...',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_webViewError != null)
            _PlayerErrorOverlay(
              message: _webViewError!,
              onReload: _reloadCurrentStream,
              onChooseServer: _scrollToServers,
              onOpenBrowser: () => _openExternalUrl(streamUrl),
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
    final activeUrl = _activeStreamUrl ?? detail.defaultStreamingUrl;

    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Episode title + release time + link back to Anime Detail
          Text(
            detail.title.isNotEmpty ? detail.title : detail.normalizedLabel,
            style: textTheme.titleLarge?.copyWith(height: 1.3),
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
                  onPressed: () => context.push('/anime/$resolvedAnimeId'),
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
          const SizedBox(height: 14),

          // Prev / Next episode navigation
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      detail.hasPrevEpisode && detail.prevEpisode != null
                          ? () => _navigateToEpisode(
                                detail,
                                detail.prevEpisode!.episodeId,
                              )
                          : null,
                  icon: const Icon(Icons.skip_previous_rounded, size: 18),
                  label: const Text(
                    'Sebelumnya',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      detail.hasNextEpisode && detail.nextEpisode != null
                          ? () => _navigateToEpisode(
                                detail,
                                detail.nextEpisode!.episodeId,
                              )
                          : null,
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: const Text(
                    'Berikutnya',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Action Row: Buka di Browser + Download
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: activeUrl.isEmpty
                      ? null
                      : () => _openExternalUrl(activeUrl),
                  icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                  label: const Text(
                    'Buka di Browser',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showDownloadSheet(detail),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text(
                    'Download',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Pilih Server & Resolusi
          AnimatedContainer(
            key: _serverSectionKey,
            duration: const Duration(milliseconds: 250),
            width: double.infinity,
            padding: const EdgeInsets.all(14),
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
                    const Icon(
                      Icons.dns_outlined,
                      size: 18,
                      color: AppColors.accentText,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Pilih Server & Resolusi',
                      style: textTheme.titleSmall,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ServerChip(
                      label: 'Default',
                      selected: _selectedServerId == null,
                      loading: false,
                      onTap: () => _selectDefaultServer(detail),
                    ),
                  ],
                ),
                for (final group in detail.serverQualities) ...[
                  const SizedBox(height: 12),
                  Text(
                    group.title,
                    style: textTheme.labelSmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: group.serverList.map((mirror) {
                      final isSelected = _selectedServerId == mirror.serverId;
                      final isLoading = _loadingServerId == mirror.serverId;
                      return _ServerChip(
                        label: mirror.title,
                        selected: isSelected,
                        loading: isLoading,
                        onTap: () => _selectMirrorServer(
                          mirror,
                          qualityLabel: group.title,
                        ),
                      );
                    }).toList(growable: false),
                  ),
                ],
                if (detail.serverQualities.isEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Hanya server default yang tersedia untuk episode ini.',
                    style: textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),

          // Daftar Episode ringkas
          if (detail.episodeList.isNotEmpty) ...[
            const SizedBox(height: 24),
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
            const SizedBox(height: 12),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: detail.episodeList.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final ep = detail.episodeList[index];
                final isCurrent = ep.episodeId == widget.episodeId;
                return Material(
                  color: isCurrent
                      ? AppColors.accent.withValues(alpha: 0.16)
                      : AppColors.surface,
                  borderRadius: AppRadii.borderMd,
                  child: InkWell(
                    onTap: isCurrent
                        ? null
                        : () => _navigateToEpisode(detail, ep.episodeId),
                    borderRadius: AppRadii.borderMd,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: AppRadii.borderMd,
                        border: Border.all(
                          color: isCurrent
                              ? AppColors.accentCue
                              : AppColors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isCurrent
                                ? Icons.graphic_eq_rounded
                                : Icons.play_arrow_rounded,
                            size: 18,
                            color: isCurrent
                                ? AppColors.accentText
                                : AppColors.textMuted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              ep.normalizedLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                color: isCurrent
                                    ? AppColors.accentText
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (isCurrent)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: const BoxDecoration(
                                color: AppColors.accent,
                                borderRadius: AppRadii.borderSm,
                              ),
                              child: Text(
                                'Sedang diputar',
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.onAccent,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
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

class _ServerChip extends StatelessWidget {
  const _ServerChip({
    required this.label,
    required this.selected,
    required this.loading,
    required this.onTap,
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.onAccent,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: selected
                          ? AppColors.onAccent
                          : AppColors.textPrimary,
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
    required this.onOpenBrowser,
  });

  final String message;
  final VoidCallback? onReload;
  final VoidCallback onChooseServer;
  final VoidCallback? onOpenBrowser;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      color: const Color(0xEE111113),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      alignment: Alignment.center,
      child: SingleChildScrollView(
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
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onReload != null)
                  FilledButton.icon(
                    onPressed: onReload,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Muat Ulang'),
                  ),
                OutlinedButton.icon(
                  onPressed: onChooseServer,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.dns_outlined, size: 16),
                  label: const Text('Pilih Server Lain'),
                ),
                if (onOpenBrowser != null)
                  OutlinedButton.icon(
                    onPressed: onOpenBrowser,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.open_in_browser_rounded, size: 16),
                    label: const Text('Buka di Browser'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerPickerBottomSheet extends StatelessWidget {
  const _ServerPickerBottomSheet({
    required this.qualities,
    required this.selectedServerId,
    required this.onSelectDefault,
    required this.onSelectMirror,
  });

  final List<ServerQualityGroup> qualities;
  final String? selectedServerId;
  final VoidCallback onSelectDefault;
  final void Function(String qualityTitle, ServerMirror mirror) onSelectMirror;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.78,
        ),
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
                  const Icon(
                    Icons.tune_rounded,
                    color: AppColors.accentText,
                    size: 20,
                  ),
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
              Text(
                'Posisi pemutaran akan dilanjutkan setelah berpindah server.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _ServerChip(
                            label: 'Default',
                            selected: selectedServerId == null,
                            loading: false,
                            onTap: onSelectDefault,
                          ),
                        ],
                      ),
                      for (final group in qualities) ...[
                        const SizedBox(height: 14),
                        Text(
                          group.title,
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: group.serverList.map((mirror) {
                            return _ServerChip(
                              label: mirror.title,
                              selected: selectedServerId == mirror.serverId,
                              loading: false,
                              onTap: () => onSelectMirror(group.title, mirror),
                            );
                          }).toList(growable: false),
                        ),
                      ],
                      if (qualities.isEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Hanya server default yang tersedia untuk episode ini.',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DownloadBottomSheet extends StatelessWidget {
  const _DownloadBottomSheet({
    required this.episodeLabel,
    required this.qualities,
    required this.onSelectMirror,
  });

  final String episodeLabel;
  final List<DownloadQualityGroup> qualities;
  final ValueChanged<String> onSelectMirror;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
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
                  const Icon(
                    Icons.download_rounded,
                    color: AppColors.accentText,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Download $episodeLabel',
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
              Text(
                'Tautan unduhan akan dibuka di browser perangkatmu.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              if (qualities.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: AppEmptyView(
                    icon: Icons.file_download_off_outlined,
                    title: 'Link Download Belum Tersedia',
                    message:
                        'Belum ada tautan unduhan yang tersedia untuk episode ini.',
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: qualities.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final group = qualities[index];
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.elevated,
                          borderRadius: AppRadii.borderMd,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    group.title,
                                    style: textTheme.titleSmall,
                                  ),
                                ),
                                if (group.size != null &&
                                    group.size!.trim().isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface,
                                      borderRadius: AppRadii.borderSm,
                                      border:
                                          Border.all(color: AppColors.border),
                                    ),
                                    child: Text(
                                      group.size!,
                                      style: textTheme.labelSmall?.copyWith(
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: group.urls.map((mirror) {
                                return OutlinedButton.icon(
                                  onPressed: () => onSelectMirror(mirror.url),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 14,
                                  ),
                                  label: Text(mirror.title),
                                );
                              }).toList(growable: false),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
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
                children: [
                  const SkeletonBox(height: 22, width: double.infinity),
                  const SizedBox(height: 8),
                  const SkeletonBox(height: 14, width: 160),
                  const SizedBox(height: 16),
                  const Row(
                    children: [
                      Expanded(child: SkeletonBox(height: 44)),
                      SizedBox(width: 10),
                      Expanded(child: SkeletonBox(height: 44)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Row(
                    children: [
                      Expanded(child: SkeletonBox(height: 44)),
                      SizedBox(width: 10),
                      Expanded(child: SkeletonBox(height: 44)),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const SkeletonBox(height: 140, width: double.infinity),
                  const SizedBox(height: 20),
                  const SkeletonBox(height: 18, width: 130),
                  const SizedBox(height: 12),
                  ...List.generate(
                    4,
                    (_) => const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: SkeletonBox(height: 48, width: double.infinity),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
