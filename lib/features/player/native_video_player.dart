import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/network/animeverse_client.dart';
import '../../core/storage/local_library_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/anime_models.dart';
import 'player_device_controls.dart';

/// Supported playback speed presets.
const List<double> kPlaybackSpeeds = <double>[
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  2.0,
];

/// Formats a [Duration] as `MM:SS` or `H:MM:SS`, clamping negative values to
/// `00:00`.
String formatVideoDuration(Duration duration) {
  if (duration.isNegative) return '00:00';
  final totalSeconds = duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}

enum _HudKind { brightness, volume }

/// Controller passed into [NativeVideoPlayer] so parent (`PlayerScreen`) can
/// detach the live [VideoPlayerController] for seamless mini-player handoff.
class NativeVideoPlayerHandle {
  VideoPlayerController? Function()? _detach;

  VideoPlayerController? detachController() => _detach?.call();
}

/// Netflix-style native video player powered by `video_player` (Media3/ExoPlayer
/// on Android) with:
/// - network & offline local-file playback
/// - live controller restore/handoff for minimized mini-player mode
/// - notification-shade safe lifecycle (does NOT pause on `inactive`)
/// - immediate tap-to-toggle overlay & faster 2.2s auto-hide
/// - double-tap left/right seek working when overlay is active OR hidden
/// - single top-right server/resolution chip (no bottom duplicate)
/// - Skip Intro & Outro (API timestamps + optional smart estimation + auto-skip)
class NativeVideoPlayer extends StatefulWidget {
  const NativeVideoPlayer({
    super.key,
    required this.streamUrl,
    required this.animeTitle,
    required this.episodeLabel,
    required this.activeServerLabel,
    required this.isFullscreen,
    required this.hasPrevEpisode,
    required this.hasNextEpisode,
    required this.onToggleFullscreen,
    required this.onBack,
    required this.onOpenServerPicker,
    this.isLocalFile = false,
    this.existingController,
    this.handle,
    this.skipTimes,
    this.settings = const AppSettings(),
    this.initialPosition,
    this.onPositionChanged,
    this.onProgressReport,
    this.onPrevEpisode,
    this.onNextEpisode,
    this.onLockChanged,
  });

  final String streamUrl;
  final String animeTitle;
  final String episodeLabel;
  final String activeServerLabel;
  final bool isFullscreen;
  final bool hasPrevEpisode;
  final bool hasNextEpisode;
  final bool isLocalFile;
  final VideoPlayerController? existingController;
  final NativeVideoPlayerHandle? handle;
  final EpisodeSkipTimes? skipTimes;
  final AppSettings settings;
  final Duration? initialPosition;
  final ValueChanged<Duration>? onPositionChanged;
  final void Function(Duration position, Duration duration, bool reachedOutro)?
      onProgressReport;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onBack;
  final VoidCallback? onPrevEpisode;
  final VoidCallback? onNextEpisode;
  final VoidCallback onOpenServerPicker;
  final ValueChanged<bool>? onLockChanged;

  @override
  State<NativeVideoPlayer> createState() => _NativeVideoPlayerState();
}

class _NativeVideoPlayerState extends State<NativeVideoPlayer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _controllerDetached = false;
  bool _isInitializing = true;
  String? _errorMessage;

  bool _showControls = true;
  bool _isLocked = false;
  bool _showUnlockButton = false;

  bool _isScrubbing = false;
  double _scrubMillis = 0;
  double _playbackSpeed = 1.0;

  double _brightness = 0.5;
  double _volume = 0.5;
  _HudKind? _activeHud;
  double _dragStartValue = 0.5;
  double _dragStartDy = 0;
  bool _isDraggingLeft = false;

  String? _seekFeedbackText;
  bool _seekFeedbackRight = true;

  bool _lastKeepScreenOn = false;
  int _lastReportedSecond = -1;
  int _lastProgressPersistSecond = -1;
  int _initGeneration = 0;

  // Skip Intro / Outro state.
  bool _autoSkippedIntro = false;
  bool _outroCountdownActive = false;
  bool _outroCountdownCancelled = false;
  int _outroCountdownSeconds = 3;
  bool _reportedOutro = false;

  Timer? _hideControlsTimer;
  Timer? _hideUnlockTimer;
  Timer? _hideHudTimer;
  Timer? _hideSeekFeedbackTimer;
  Timer? _outroTimer;

  static const Duration _autoHideDuration = Duration(milliseconds: 2200);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.handle?._detach = _detachController;
    unawaited(_syncInitialDeviceLevels());

    final existing = widget.existingController;
    if (existing != null && existing.value.isInitialized) {
      _attachExistingController(existing);
    } else {
      unawaited(
        _initializeController(
          widget.streamUrl,
          widget.initialPosition,
          isLocalFile: widget.isLocalFile,
        ),
      );
    }
  }

  @override
  void didUpdateWidget(covariant NativeVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.handle != widget.handle) {
      oldWidget.handle?._detach = null;
      widget.handle?._detach = _detachController;
    }
    if (oldWidget.streamUrl != widget.streamUrl ||
        oldWidget.isLocalFile != widget.isLocalFile) {
      _autoSkippedIntro = false;
      _reportedOutro = false;
      _cancelOutroCountdown(resetCancelled: true);
      unawaited(
        _initializeController(
          widget.streamUrl,
          widget.initialPosition,
          isLocalFile: widget.isLocalFile,
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    // Only pause when the app genuinely enters background (`paused`/`detached`).
    // Do NOT pause on `inactive` (notification shade / volume overlay).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _reportCurrentProgress();
      if (controller.value.isPlaying) {
        unawaited(controller.pause());
      }
      unawaited(_updateKeepScreenOn(false));
    }
  }

  VideoPlayerController? _detachController() {
    final controller = _controller;
    if (controller == null) return null;
    _reportCurrentProgress();
    _controllerDetached = true;
    controller.removeListener(_handleControllerUpdate);
    _controller = null;
    return controller;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.handle?._detach = null;
    _hideControlsTimer?.cancel();
    _hideUnlockTimer?.cancel();
    _hideHudTimer?.cancel();
    _hideSeekFeedbackTimer?.cancel();
    _outroTimer?.cancel();

    final controller = _controller;
    _controller = null;
    if (controller != null && !_controllerDetached) {
      _reportProgressFrom(controller.value);
      controller.removeListener(_handleControllerUpdate);
      unawaited(controller.dispose());
    }
    unawaited(PlayerDeviceControls.setKeepScreenOn(false));
    unawaited(PlayerDeviceControls.resetBrightness());
    super.dispose();
  }

  void _attachExistingController(VideoPlayerController controller) {
    _controllerDetached = false;
    _controller = controller;
    controller.addListener(_handleControllerUpdate);
    _isInitializing = false;
    _errorMessage = null;
    _lastReportedSecond = -1;
    _lastProgressPersistSecond = -1;
    unawaited(controller.setPlaybackSpeed(_playbackSpeed));
    if (!controller.value.isPlaying) {
      unawaited(controller.play());
    }
    _scheduleHideControls();
  }

  Future<void> _syncInitialDeviceLevels() async {
    final brightness = await PlayerDeviceControls.getBrightness();
    final volume = await PlayerDeviceControls.getVolume();
    if (!mounted) return;
    _brightness = brightness;
    _volume = volume;
  }

  Future<void> _initializeController(
    String url,
    Duration? seekToPosition, {
    required bool isLocalFile,
  }) async {
    final generation = ++_initGeneration;
    _controllerDetached = false;
    final previous = _controller;
    _controller = null;
    if (previous != null) {
      previous.removeListener(_handleControllerUpdate);
      unawaited(previous.dispose());
    }

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _errorMessage = null;
        _showControls = true;
      });
    }

    final VideoPlayerController controller;
    if (isLocalFile) {
      final file = File(url);
      if (!await file.exists()) {
        if (!mounted || generation != _initGeneration) return;
        setState(() {
          _isInitializing = false;
          _errorMessage = 'Berkas offline tidak ditemukan di perangkat.';
        });
        return;
      }
      controller = VideoPlayerController.file(file);
    } else {
      final uri = Uri.tryParse(url.trim());
      if (uri == null || !uri.hasScheme) {
        if (!mounted || generation != _initGeneration) return;
        setState(() {
          _isInitializing = false;
          _errorMessage = 'Tautan video tidak valid. Silakan pilih server lain.';
        });
        return;
      }
      controller = VideoPlayerController.networkUrl(
        uri,
        httpHeaders: <String, String>{
          'User-Agent': kAnimeVerseUserAgent,
        },
      );
    }

    try {
      await controller.initialize();
      if (!mounted || generation != _initGeneration) {
        unawaited(controller.dispose());
        return;
      }

      if (seekToPosition != null &&
          seekToPosition > Duration.zero &&
          seekToPosition < controller.value.duration) {
        await controller.seekTo(seekToPosition);
      }

      await controller.setPlaybackSpeed(_playbackSpeed);
      controller.addListener(_handleControllerUpdate);
      _controller = controller;
      _lastReportedSecond = -1;
      _lastProgressPersistSecond = -1;

      setState(() {
        _isInitializing = false;
        _errorMessage = null;
      });

      await controller.play();
      _scheduleHideControls();
    } catch (_) {
      unawaited(controller.dispose());
      if (!mounted || generation != _initGeneration) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = isLocalFile
            ? 'Gagal memutar berkas offline.'
            : 'Video gagal diputar dari server ini. Coba muat ulang atau pilih server lain.';
      });
    }
  }

  void _reportCurrentProgress() {
    final controller = _controller;
    if (controller == null) return;
    _reportProgressFrom(controller.value);
  }

  void _reportProgressFrom(VideoPlayerValue value) {
    if (!value.isInitialized || value.duration <= Duration.zero) return;
    final inOutro = _isInOutroWindow(value.position, value.duration);
    if (inOutro) _reportedOutro = true;
    widget.onProgressReport?.call(
      value.position,
      value.duration,
      _reportedOutro ||
          (value.position.inMilliseconds / value.duration.inMilliseconds >=
              kWatchedThresholdFraction),
    );
  }

  bool _isInIntroWindow(Duration position, Duration duration) {
    final posSec = position.inMilliseconds / 1000.0;
    final op = widget.skipTimes?.op;
    if (op != null) return op.contains(posSec);
    if (widget.settings.useEstimatedSkipTimes &&
        duration.inSeconds >= 300 &&
        posSec >= 0 &&
        posSec < 150) {
      return true;
    }
    return false;
  }

  bool _isInOutroWindow(Duration position, Duration duration) {
    if (duration <= Duration.zero) return false;
    final posSec = position.inMilliseconds / 1000.0;
    final durSec = duration.inMilliseconds / 1000.0;
    final ed = widget.skipTimes?.ed;
    if (ed != null) return ed.contains(posSec);
    if (widget.settings.useEstimatedSkipTimes &&
        durSec >= 300 &&
        posSec >= durSec - 90 &&
        posSec < durSec - 1) {
      return true;
    }
    return false;
  }

  void _handleSkipIntro() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final op = widget.skipTimes?.op;
    final target = op != null
        ? Duration(milliseconds: (op.endSeconds * 1000).round())
        : controller.value.position + const Duration(seconds: 85);
    final duration = controller.value.duration;
    final clamped =
        duration > Duration.zero && target > duration ? duration : target;
    unawaited(controller.seekTo(clamped));
    _autoSkippedIntro = true;
    widget.onPositionChanged?.call(clamped);
    if (mounted) setState(() {});
  }

  void _handleSkipOutroOrNext() {
    _cancelOutroCountdown(resetCancelled: true);
    if (widget.hasNextEpisode && widget.onNextEpisode != null) {
      _reportedOutro = true;
      _reportCurrentProgress();
      widget.onNextEpisode!.call();
      return;
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final dur = controller.value.duration;
    if (dur > Duration.zero) {
      _reportedOutro = true;
      unawaited(controller.seekTo(dur));
    }
  }

  void _startOutroCountdown() {
    if (_outroCountdownActive ||
        _outroCountdownCancelled ||
        !widget.hasNextEpisode ||
        widget.onNextEpisode == null) {
      return;
    }
    _outroCountdownActive = true;
    _outroCountdownSeconds = 3;
    _outroTimer?.cancel();
    _outroTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_outroCountdownSeconds <= 1) {
        timer.cancel();
        _outroCountdownActive = false;
        _handleSkipOutroOrNext();
      } else {
        setState(() {
          _outroCountdownSeconds--;
        });
      }
    });
    if (mounted) setState(() {});
  }

  void _cancelOutroCountdown({bool resetCancelled = false}) {
    _outroTimer?.cancel();
    _outroTimer = null;
    if (_outroCountdownActive || resetCancelled) {
      _outroCountdownActive = false;
      _outroCountdownCancelled = !resetCancelled;
      if (mounted) setState(() {});
    }
  }

  void _handleControllerUpdate() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final value = controller.value;

    unawaited(_updateKeepScreenOn(value.isPlaying));

    if (value.hasError && _errorMessage == null) {
      setState(() {
        _errorMessage =
            'Terjadi gangguan saat memutar video. Coba muat ulang atau ganti server.';
      });
      return;
    }

    final currentSec = value.position.inSeconds;
    if (currentSec != _lastReportedSecond) {
      _lastReportedSecond = currentSec;
      widget.onPositionChanged?.call(value.position);

      // Persist progress every 5 seconds during playback.
      if (currentSec - _lastProgressPersistSecond >= 5 ||
          currentSec < _lastProgressPersistSecond) {
        _lastProgressPersistSecond = currentSec;
        _reportProgressFrom(value);
      }

      // Auto-skip intro (only for confirmed API `op` timestamps).
      final apiOp = widget.skipTimes?.op;
      if (widget.settings.autoSkipIntro &&
          !_autoSkippedIntro &&
          apiOp != null &&
          apiOp.contains(value.position.inMilliseconds / 1000.0)) {
        _handleSkipIntro();
      }

      // Outro detection + optional auto-skip outro / next episode.
      final inOutro = _isInOutroWindow(value.position, value.duration);
      if (inOutro) {
        _reportedOutro = true;
        if (widget.settings.autoSkipOutro &&
            widget.hasNextEpisode &&
            value.isPlaying) {
          _startOutroCountdown();
        }
      } else if (_outroCountdownActive) {
        _cancelOutroCountdown(resetCancelled: true);
      }
    }

    // Auto-play next episode when current finishes.
    if (value.isInitialized &&
        value.duration > Duration.zero &&
        value.position >= value.duration - const Duration(milliseconds: 400) &&
        !value.isPlaying) {
      _reportedOutro = true;
      _reportProgressFrom(value);
      if (widget.settings.autoPlayNextEpisode &&
          widget.hasNextEpisode &&
          !_outroCountdownActive &&
          !_outroCountdownCancelled) {
        _startOutroCountdown();
      }
    }

    if (!_isScrubbing) {
      setState(() {});
    }
  }

  Future<void> _updateKeepScreenOn(bool enabled) async {
    if (_lastKeepScreenOn == enabled) return;
    _lastKeepScreenOn = enabled;
    await PlayerDeviceControls.setKeepScreenOn(enabled);
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    final isPlaying = _controller?.value.isPlaying ?? false;
    if (!isPlaying || _isScrubbing || _errorMessage != null) return;
    _hideControlsTimer = Timer(_autoHideDuration, () {
      if (!mounted || _isScrubbing) return;
      setState(() {
        _showControls = false;
      });
    });
  }

  void _toggleControls() {
    if (_isLocked) {
      setState(() {
        _showUnlockButton = !_showUnlockButton;
      });
      _hideUnlockTimer?.cancel();
      if (_showUnlockButton) {
        _hideUnlockTimer = Timer(const Duration(seconds: 2), () {
          if (!mounted) return;
          setState(() {
            _showUnlockButton = false;
          });
        });
      }
      return;
    }

    setState(() {
      _showControls = !_showControls;
    });
    if (_showControls) {
      _scheduleHideControls();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  void _setLocked(bool locked) {
    _hideControlsTimer?.cancel();
    _hideUnlockTimer?.cancel();
    setState(() {
      _isLocked = locked;
      _showControls = !locked;
      _showUnlockButton = locked;
    });
    widget.onLockChanged?.call(locked);
    if (locked) {
      _hideUnlockTimer = Timer(const Duration(seconds: 2), () {
        if (!mounted) return;
        setState(() {
          _showUnlockButton = false;
        });
      });
    } else {
      _scheduleHideControls();
    }
  }

  Future<void> _togglePlayPause() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
      _reportProgressFrom(controller.value);
      _hideControlsTimer?.cancel();
      if (mounted) {
        setState(() {
          _showControls = true;
        });
      }
    } else {
      if (controller.value.duration > Duration.zero &&
          controller.value.position >= controller.value.duration) {
        await controller.seekTo(Duration.zero);
      }
      await controller.play();
      _scheduleHideControls();
    }
  }

  Future<void> _seekBy(Duration delta, {bool showBadge = false}) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final duration = controller.value.duration;
    var target = controller.value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    await controller.seekTo(target);
    widget.onPositionChanged?.call(target);

    if (showBadge) {
      _hideSeekFeedbackTimer?.cancel();
      final sec = delta.inSeconds.abs();
      setState(() {
        _seekFeedbackRight = !delta.isNegative;
        _seekFeedbackText = delta.isNegative ? '-${sec}d' : '+${sec}d';
      });
      _hideSeekFeedbackTimer = Timer(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        setState(() {
          _seekFeedbackText = null;
        });
      });
    }
    if (_showControls) _scheduleHideControls();
  }

  void _handleDoubleTap(TapDownDetails details, BoxConstraints constraints) {
    if (_isLocked || _controller == null || !_controller!.value.isInitialized) {
      return;
    }
    final seekSec = widget.settings.doubleTapSeekSeconds;
    final isRight = details.localPosition.dx >= constraints.maxWidth / 2;
    unawaited(
      _seekBy(
        Duration(seconds: isRight ? seekSec : -seekSec),
        showBadge: true,
      ),
    );
  }

  Future<void> _handleVerticalDragStart(
    DragStartDetails details,
    BoxConstraints constraints,
  ) async {
    if (_isLocked) return;
    _isDraggingLeft = details.localPosition.dx < constraints.maxWidth / 2;
    _dragStartDy = details.localPosition.dy;
    _hideHudTimer?.cancel();

    if (_isDraggingLeft) {
      _brightness = await PlayerDeviceControls.getBrightness();
      _dragStartValue = _brightness;
      if (!mounted) return;
      setState(() {
        _activeHud = _HudKind.brightness;
      });
    } else {
      _volume = await PlayerDeviceControls.getVolume();
      _dragStartValue = _volume;
      if (!mounted) return;
      setState(() {
        _activeHud = _HudKind.volume;
      });
    }
  }

  void _handleVerticalDragUpdate(
    DragUpdateDetails details,
    BoxConstraints constraints,
  ) {
    if (_isLocked || _activeHud == null) return;
    final height = constraints.maxHeight <= 0 ? 240.0 : constraints.maxHeight;
    final delta = (_dragStartDy - details.localPosition.dy) / (height * 0.72);
    final nextValue = (_dragStartValue + delta).clamp(0.0, 1.0);

    if (_activeHud == _HudKind.brightness) {
      _brightness = nextValue;
      unawaited(PlayerDeviceControls.setBrightness(nextValue));
    } else {
      _volume = nextValue;
      unawaited(PlayerDeviceControls.setVolume(nextValue));
    }
    setState(() {});
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (_activeHud == null) return;
    _hideHudTimer?.cancel();
    _hideHudTimer = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      setState(() {
        _activeHud = null;
      });
    });
  }

  void _showSpeedPicker() {
    _hideControlsTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) {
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
                    const Icon(
                      Icons.speed_rounded,
                      color: AppColors.accentText,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Kecepatan Pemutaran',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kPlaybackSpeeds.map((speed) {
                    final selected = (_playbackSpeed - speed).abs() < 0.01;
                    final label = speed == 1.0 ? '1.0x (Normal)' : '${speed}x';
                    return ChoiceChip(
                      label: Text(label),
                      selected: selected,
                      selectedColor: AppColors.accent,
                      labelStyle: TextStyle(
                        color: selected
                            ? AppColors.onAccent
                            : AppColors.textPrimary,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                      onSelected: (_) async {
                        Navigator.of(sheetContext).pop();
                        _playbackSpeed = speed;
                        await _controller?.setPlaybackSpeed(speed);
                        if (!mounted) return;
                        setState(() {});
                        _scheduleHideControls();
                      },
                    );
                  }).toList(growable: false),
                ),
              ],
            ),
          ),
        );
      },
    ).whenComplete(() {
      if (mounted && _showControls) {
        _scheduleHideControls();
      }
    });
  }

  void _reload() {
    unawaited(
      _initializeController(
        widget.streamUrl,
        widget.initialPosition,
        isLocalFile: widget.isLocalFile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final value = controller?.value;
    final initialized = controller != null && value != null && value.isInitialized;
    final isBuffering = value?.isBuffering ?? false;
    final isPlaying = value?.isPlaying ?? false;
    final duration = initialized ? value.duration : Duration.zero;
    final rawPosition = initialized ? value.position : Duration.zero;
    final maxMillis =
        duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
    final displayedMillis = _isScrubbing
        ? _scrubMillis.clamp(0.0, maxMillis)
        : rawPosition.inMilliseconds.toDouble().clamp(0.0, maxMillis);

    double bufferedFraction = 0;
    if (initialized &&
        value.buffered.isNotEmpty &&
        duration.inMilliseconds > 0) {
      bufferedFraction = (value.buffered.last.end.inMilliseconds /
              duration.inMilliseconds)
          .clamp(0.0, 1.0);
    }

    final showSkipIntro = initialized &&
        !_isLocked &&
        _errorMessage == null &&
        _isInIntroWindow(rawPosition, duration);
    final showSkipOutro = initialized &&
        !_isLocked &&
        _errorMessage == null &&
        !showSkipIntro &&
        _isInOutroWindow(rawPosition, duration);

    return LayoutBuilder(
      builder: (context, constraints) {
        return ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (initialized)
                Center(
                  child: AspectRatio(
                    aspectRatio: value.aspectRatio > 0
                        ? value.aspectRatio
                        : 16 / 9,
                    child: VideoPlayer(controller),
                  ),
                ),

              // Gesture layer covering the entire video canvas.
              // Works both when overlay is visible AND hidden.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleControls,
                  onDoubleTapDown: (details) =>
                      _handleDoubleTap(details, constraints),
                  onDoubleTap: () {},
                  onVerticalDragStart: (details) =>
                      unawaited(_handleVerticalDragStart(details, constraints)),
                  onVerticalDragUpdate: (details) =>
                      _handleVerticalDragUpdate(details, constraints),
                  onVerticalDragEnd: _handleVerticalDragEnd,
                ),
              ),

              // Loading spinner when initializing or buffering (with controls hidden).
              if ((_isInitializing || (isBuffering && !_showControls)) &&
                  _errorMessage == null)
                const IgnorePointer(
                  child: Center(
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.8,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                ),

              // Double-tap seek feedback pill.
              if (_seekFeedbackText != null)
                IgnorePointer(
                  child: Align(
                    alignment: _seekFeedbackRight
                        ? const Alignment(0.55, 0)
                        : const Alignment(-0.55, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _seekFeedbackRight
                                ? Icons.forward_10_rounded
                                : Icons.replay_10_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _seekFeedbackText!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Vertical brightness / volume gesture HUD.
              if (_activeHud != null)
                IgnorePointer(
                  child: Center(
                    child: _GestureHud(
                      isBrightness: _activeHud == _HudKind.brightness,
                      value: _activeHud == _HudKind.brightness
                          ? _brightness
                          : _volume,
                    ),
                  ),
                ),

              // Controls overlay (unlocked). Gradient backdrop uses IgnorePointer
              // so tapping/double-tapping empty areas always hits the gesture layer.
              if (!_isLocked && _errorMessage == null)
                AnimatedOpacity(
                  opacity: _showControls ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: _buildControlsOverlay(
                    context: context,
                    interactive: _showControls,
                    isPlaying: isPlaying,
                    isBuffering: isBuffering || _isInitializing,
                    displayedMillis: displayedMillis,
                    maxMillis: maxMillis,
                    bufferedFraction: bufferedFraction,
                    duration: duration,
                    initialized: initialized,
                  ),
                ),

              // Floating Skip Intro button (top-left when controls visible so it never overlaps center/seek controls).
              if (showSkipIntro)
                Positioned(
                  left: _showControls ? (widget.isFullscreen ? 20 : 10) : null,
                  top: _showControls ? (widget.isFullscreen ? 62 : 10) : null,
                  right: _showControls ? null : (widget.isFullscreen ? 20 : 10),
                  bottom: _showControls ? null : (widget.isFullscreen ? 42 : 44),
                  child: _SkipPillButton(
                    label: widget.skipTimes?.op != null
                        ? 'Lewati Intro'
                        : 'Lewati Intro (+85d)',
                    icon: Icons.skip_next_rounded,
                    subtle: !_showControls,
                    onTap: _handleSkipIntro,
                  ),
                ),

              // Floating Skip Outro / Auto-next button.
              if (showSkipOutro)
                Positioned(
                  left: _showControls ? (widget.isFullscreen ? 20 : 10) : null,
                  top: _showControls ? (widget.isFullscreen ? 62 : 10) : null,
                  right: _showControls ? null : (widget.isFullscreen ? 20 : 10),
                  bottom: _showControls ? null : (widget.isFullscreen ? 42 : 44),
                  child: _outroCountdownActive
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _SkipPillButton(
                              label: 'Batal',
                              icon: Icons.close_rounded,
                              subtle: true,
                              onTap: () => _cancelOutroCountdown(),
                            ),
                            const SizedBox(width: 8),
                            _SkipPillButton(
                              label: 'Ep. Berikutnya (${_outroCountdownSeconds}d)',
                              icon: Icons.skip_next_rounded,
                              onTap: _handleSkipOutroOrNext,
                            ),
                          ],
                        )
                      : _SkipPillButton(
                          label: widget.hasNextEpisode
                              ? 'Episode Berikutnya'
                              : 'Lewati Outro',
                          icon: Icons.skip_next_rounded,
                          onTap: _handleSkipOutroOrNext,
                        ),
                ),

              // Screen lock overlay.
              if (_isLocked && _showUnlockButton && _errorMessage == null)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: widget.isFullscreen ? 28 : 16,
                    ),
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(28),
                      child: InkWell(
                        onTap: () => _setLocked(false),
                        borderRadius: BorderRadius.circular(28),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: Colors.white30),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.lock_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Ketuk untuk Buka Kunci',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Error overlay (no "Buka di Browser" button).
              if (_errorMessage != null) _buildErrorOverlay(context),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControlsOverlay({
    required BuildContext context,
    required bool interactive,
    required bool isPlaying,
    required bool isBuffering,
    required double displayedMillis,
    required double maxMillis,
    required double bufferedFraction,
    required Duration duration,
    required bool initialized,
  }) {
    final horizontalPad = widget.isFullscreen ? 20.0 : 12.0;

    return Stack(
      children: [
        // Non-blocking gradient backdrop.
        const Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0xCC000000),
                    Color(0x22000000),
                    Color(0x22000000),
                    Color(0xD9000000),
                  ],
                  stops: <double>[0.0, 0.25, 0.72, 1.0],
                ),
              ),
            ),
          ),
        ),

        // Top bar: Back + Title/Episode (in fullscreen) + single Server/Quality chip.
        Positioned(
          top: widget.isFullscreen ? 10 : 6,
          left: horizontalPad,
          right: horizontalPad,
          child: IgnorePointer(
            ignoring: !interactive,
            child: Row(
              children: [
                if (widget.isFullscreen) ...[
                  IconButton(
                    tooltip: 'Keluar layar penuh',
                    onPressed: widget.onBack,
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.animeTitle.isNotEmpty
                              ? widget.animeTitle
                              : widget.episodeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.episodeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                ] else
                  const Spacer(),
                if (!widget.isLocalFile)
                  Material(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: AppRadii.borderSm,
                    child: InkWell(
                      onTap: () {
                        _hideControlsTimer?.cancel();
                        widget.onOpenServerPicker();
                      },
                      borderRadius: AppRadii.borderSm,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: AppRadii.borderSm,
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.tune_rounded,
                              color: Colors.white,
                              size: 14,
                            ),
                            const SizedBox(width: 5),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 130),
                              child: Text(
                                widget.activeServerLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: AppRadii.borderSm,
                      border: Border.all(color: const Color(0xFF4CAF50)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.offline_pin_rounded,
                          color: Color(0xFF4CAF50),
                          size: 14,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Offline',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Center playback row: Prev | Play/Pause | Next (skip buttons removed — use double-tap).
        Center(
          child: IgnorePointer(
            ignoring: !interactive,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CenterControlButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: 'Episode sebelumnya',
                  size: widget.isFullscreen ? 38 : 30,
                  onTap: widget.hasPrevEpisode ? widget.onPrevEpisode : null,
                ),
                SizedBox(width: widget.isFullscreen ? 34 : 22),
                SizedBox(
                  width: widget.isFullscreen ? 68 : 54,
                  height: widget.isFullscreen ? 68 : 54,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.48),
                    shape: const CircleBorder(
                      side: BorderSide(color: Colors.white30, width: 1.2),
                    ),
                    child: InkWell(
                      onTap: initialized
                          ? () => unawaited(_togglePlayPause())
                          : null,
                      customBorder: const CircleBorder(),
                      child: Center(
                        child: isBuffering
                            ? const SizedBox(
                                width: 26,
                                height: 26,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: widget.isFullscreen ? 42 : 34,
                              ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: widget.isFullscreen ? 34 : 22),
                _CenterControlButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: 'Episode berikutnya',
                  size: widget.isFullscreen ? 38 : 30,
                  onTap: widget.hasNextEpisode ? widget.onNextEpisode : null,
                ),
              ],
            ),
          ),
        ),

        // Bottom bar: timeline seek bar + Lock, Speed, Fullscreen (no duplicate server button).
        Positioned(
          left: horizontalPad,
          right: horizontalPad,
          bottom: widget.isFullscreen ? 12 : 4,
          child: IgnorePointer(
            ignoring: !interactive,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      formatVideoDuration(
                        Duration(milliseconds: displayedMillis.round()),
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: bufferedFraction,
                                minHeight: 3,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Colors.white54,
                                ),
                              ),
                            ),
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              activeTrackColor: AppColors.accent,
                              inactiveTrackColor: Colors.transparent,
                              thumbColor: AppColors.accent,
                              overlayColor:
                                  AppColors.accent.withValues(alpha: 0.25),
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 14,
                              ),
                            ),
                            child: Slider(
                              value: displayedMillis,
                              min: 0,
                              max: maxMillis,
                              onChangeStart: initialized
                                  ? (val) {
                                      _hideControlsTimer?.cancel();
                                      setState(() {
                                        _isScrubbing = true;
                                        _scrubMillis = val;
                                      });
                                    }
                                  : null,
                              onChanged: initialized
                                  ? (val) {
                                      setState(() {
                                        _scrubMillis = val;
                                      });
                                    }
                                  : null,
                              onChangeEnd: initialized
                                  ? (val) async {
                                      final target =
                                          Duration(milliseconds: val.round());
                                      await _controller?.seekTo(target);
                                      widget.onPositionChanged?.call(target);
                                      if (!mounted) return;
                                      setState(() {
                                        _isScrubbing = false;
                                      });
                                      _scheduleHideControls();
                                    }
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatVideoDuration(duration),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    _BottomActionButton(
                      icon: Icons.lock_open_rounded,
                      label: widget.isFullscreen ? 'Kunci' : null,
                      tooltip: 'Kunci layar',
                      onTap: () => _setLocked(true),
                    ),
                    const SizedBox(width: 6),
                    _BottomActionButton(
                      icon: Icons.speed_rounded,
                      label: '${_playbackSpeed}x',
                      tooltip: 'Kecepatan putar',
                      onTap: _showSpeedPicker,
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: widget.isFullscreen
                          ? 'Keluar layar penuh'
                          : 'Layar penuh',
                      onPressed: widget.onToggleFullscreen,
                      icon: Icon(
                        widget.isFullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorOverlay(BuildContext context) {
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
              _errorMessage!,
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
                FilledButton.icon(
                  onPressed: _reload,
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
                if (!widget.isLocalFile)
                  OutlinedButton.icon(
                    onPressed: widget.onOpenServerPicker,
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
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SkipPillButton extends StatelessWidget {
  const _SkipPillButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.subtle = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: subtle
          ? Colors.black.withValues(alpha: 0.72)
          : AppColors.accent.withValues(alpha: 0.92),
      borderRadius: AppRadii.borderSm,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.borderSm,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: AppRadii.borderSm,
            border: Border.all(
              color: subtle ? Colors.white30 : Colors.white24,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              Icon(icon, color: Colors.white, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenterControlButton extends StatelessWidget {
  const _CenterControlButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(
        icon,
        color: onTap != null ? Colors.white : Colors.white30,
        size: size,
      ),
    );
  }
}

class _BottomActionButton extends StatelessWidget {
  const _BottomActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.label,
  });

  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.borderSm,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: Colors.white, size: 19),
                if (label != null) ...[
                  const SizedBox(width: 5),
                  Text(
                    label!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GestureHud extends StatelessWidget {
  const _GestureHud({
    required this.isBrightness,
    required this.value,
  });

  final bool isBrightness;
  final double value;

  @override
  Widget build(BuildContext context) {
    final pct = (value * 100).round();
    final IconData icon;
    if (isBrightness) {
      icon = value > 0.65
          ? Icons.brightness_high_rounded
          : value > 0.3
              ? Icons.brightness_medium_rounded
              : Icons.brightness_low_rounded;
    } else {
      icon = value <= 0.01
          ? Icons.volume_off_rounded
          : value < 0.5
              ? Icons.volume_down_rounded
              : Icons.volume_up_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: AppRadii.borderMd,
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 22),
          const SizedBox(height: 10),
          SizedBox(
            width: 5,
            height: 92,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                FractionallySizedBox(
                  heightFactor: value.clamp(0.0, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isBrightness ? Colors.amberAccent : AppColors.accent,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '$pct%',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
