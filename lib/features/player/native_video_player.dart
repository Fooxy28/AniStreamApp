import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/network/animeverse_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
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

/// Netflix-style native video player powered by `video_player` (Media3/ExoPlayer
/// on Android) with custom overlay controls, swipe brightness/volume gestures,
/// double-tap seek ±10s, screen lock, playback speed, and in-fullscreen server
/// & episode controls.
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
    required this.onOpenBrowser,
    this.initialPosition,
    this.onPositionChanged,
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
  final Duration? initialPosition;
  final ValueChanged<Duration>? onPositionChanged;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onBack;
  final VoidCallback? onPrevEpisode;
  final VoidCallback? onNextEpisode;
  final VoidCallback onOpenServerPicker;
  final VoidCallback onOpenBrowser;
  final ValueChanged<bool>? onLockChanged;

  @override
  State<NativeVideoPlayer> createState() => _NativeVideoPlayerState();
}

class _NativeVideoPlayerState extends State<NativeVideoPlayer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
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
  int _initGeneration = 0;

  Timer? _hideControlsTimer;
  Timer? _hideUnlockTimer;
  Timer? _hideHudTimer;
  Timer? _hideSeekFeedbackTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_syncInitialDeviceLevels());
    unawaited(_initializeController(widget.streamUrl, widget.initialPosition));
  }

  @override
  void didUpdateWidget(covariant NativeVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl) {
      unawaited(
        _initializeController(widget.streamUrl, widget.initialPosition),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      if (controller.value.isPlaying) {
        unawaited(controller.pause());
      }
      unawaited(_updateKeepScreenOn(false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideControlsTimer?.cancel();
    _hideUnlockTimer?.cancel();
    _hideHudTimer?.cancel();
    _hideSeekFeedbackTimer?.cancel();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_handleControllerUpdate);
      unawaited(controller.dispose());
    }
    unawaited(PlayerDeviceControls.setKeepScreenOn(false));
    unawaited(PlayerDeviceControls.resetBrightness());
    super.dispose();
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
    Duration? seekToPosition,
  ) async {
    final generation = ++_initGeneration;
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

    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) {
      if (!mounted || generation != _initGeneration) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Tautan video tidak valid. Silakan pilih server lain.';
      });
      return;
    }

    final controller = VideoPlayerController.networkUrl(
      uri,
      httpHeaders: <String, String>{
        'User-Agent': kAnimeVerseUserAgent,
      },
    );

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
        _errorMessage =
            'Video gagal diputar dari server ini. Coba muat ulang atau pilih server lain.';
      });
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
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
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
        _hideUnlockTimer = Timer(const Duration(seconds: 3), () {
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
      _hideUnlockTimer = Timer(const Duration(seconds: 3), () {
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
      setState(() {
        _seekFeedbackRight = !delta.isNegative;
        _seekFeedbackText = delta.isNegative ? '-10d' : '+10d';
      });
      _hideSeekFeedbackTimer = Timer(const Duration(milliseconds: 650), () {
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
    final isRight = details.localPosition.dx >= constraints.maxWidth / 2;
    unawaited(
      _seekBy(
        Duration(seconds: isRight ? 10 : -10),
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
    _hideHudTimer = Timer(const Duration(milliseconds: 900), () {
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
    unawaited(_initializeController(widget.streamUrl, widget.initialPosition));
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

              // Gesture layer covering the video canvas.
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

              // Netflix-style controls overlay (unlocked).
              if (!_isLocked && _errorMessage == null)
                IgnorePointer(
                  ignoring: !_showControls,
                  child: AnimatedOpacity(
                    opacity: _showControls ? 1 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: _buildControlsOverlay(
                      context: context,
                      isPlaying: isPlaying,
                      isBuffering: isBuffering || _isInitializing,
                      displayedMillis: displayedMillis,
                      maxMillis: maxMillis,
                      bufferedFraction: bufferedFraction,
                      duration: duration,
                      initialized: initialized,
                    ),
                  ),
                ),

              // Screen lock overlay (only shows a minimal floating unlock pill on tap).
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

              // Error overlay.
              if (_errorMessage != null) _buildErrorOverlay(context),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControlsOverlay({
    required BuildContext context,
    required bool isPlaying,
    required bool isBuffering,
    required double displayedMillis,
    required double maxMillis,
    required double bufferedFraction,
    required Duration duration,
    required bool initialized,
  }) {
    final horizontalPad = widget.isFullscreen ? 20.0 : 12.0;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xCC000000),
            Color(0x33000000),
            Color(0x33000000),
            Color(0xD9000000),
          ],
          stops: <double>[0.0, 0.25, 0.72, 1.0],
        ),
      ),
      child: Stack(
        children: [
          // Top bar: Back + Title/Episode (in fullscreen) + Server/Quality chip.
          Positioned(
            top: widget.isFullscreen ? 10 : 6,
            left: horizontalPad,
            right: horizontalPad,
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
                ),
              ],
            ),
          ),

          // Center playback row: Prev | -10s | Play/Pause | +10s | Next.
          Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _CenterControlButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: 'Episode sebelumnya',
                  size: widget.isFullscreen ? 34 : 26,
                  onTap: widget.hasPrevEpisode ? widget.onPrevEpisode : null,
                ),
                SizedBox(width: widget.isFullscreen ? 26 : 14),
                _CenterControlButton(
                  icon: Icons.replay_10_rounded,
                  tooltip: 'Mundur 10 detik',
                  size: widget.isFullscreen ? 34 : 26,
                  onTap: initialized
                      ? () => unawaited(
                            _seekBy(
                              const Duration(seconds: -10),
                              showBadge: true,
                            ),
                          )
                      : null,
                ),
                SizedBox(width: widget.isFullscreen ? 26 : 14),
                SizedBox(
                  width: widget.isFullscreen ? 68 : 54,
                  height: widget.isFullscreen ? 68 : 54,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.45),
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
                SizedBox(width: widget.isFullscreen ? 26 : 14),
                _CenterControlButton(
                  icon: Icons.forward_10_rounded,
                  tooltip: 'Maju 10 detik',
                  size: widget.isFullscreen ? 34 : 26,
                  onTap: initialized
                      ? () => unawaited(
                            _seekBy(
                              const Duration(seconds: 10),
                              showBadge: true,
                            ),
                          )
                      : null,
                ),
                SizedBox(width: widget.isFullscreen ? 26 : 14),
                _CenterControlButton(
                  icon: Icons.skip_next_rounded,
                  tooltip: 'Episode berikutnya',
                  size: widget.isFullscreen ? 34 : 26,
                  onTap: widget.hasNextEpisode ? widget.onNextEpisode : null,
                ),
              ],
            ),
          ),

          // Bottom bar: timeline seek bar + Lock, Speed, Server, Fullscreen.
          Positioned(
            left: horizontalPad,
            right: horizontalPad,
            bottom: widget.isFullscreen ? 12 : 4,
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
                          // Buffered range track.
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
                    const SizedBox(width: 6),
                    _BottomActionButton(
                      icon: Icons.dns_outlined,
                      label: widget.isFullscreen ? 'Resolusi & Server' : null,
                      tooltip: 'Pilih resolusi & server',
                      onTap: () {
                        _hideControlsTimer?.cancel();
                        widget.onOpenServerPicker();
                      },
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
        ],
      ),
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
                OutlinedButton.icon(
                  onPressed: widget.onOpenBrowser,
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
