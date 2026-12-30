import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

/// Live video session kept alive while minimized into the bottom mini-player bar.
class MiniPlayerSession {
  const MiniPlayerSession({
    required this.episodeId,
    required this.animeId,
    required this.animeTitle,
    required this.episodeLabel,
    required this.poster,
    required this.streamUrl,
    required this.isLocalFile,
    required this.activeServerLabel,
    required this.controller,
  });

  final String episodeId;
  final String animeId;
  final String animeTitle;
  final String episodeLabel;
  final String poster;
  final String streamUrl;
  final bool isLocalFile;
  final String activeServerLabel;
  final VideoPlayerController controller;
}

/// Manages the docked YouTube-style bottom mini-player session.
class MiniPlayerNotifier extends Notifier<MiniPlayerSession?> {
  VideoPlayerController? _activeController;

  @override
  MiniPlayerSession? build() {
    ref.onDispose(() {
      final controller = _activeController;
      _activeController = null;
      if (controller != null) {
        unawaited(controller.dispose());
      }
    });
    return null;
  }

  /// Stores a live playing [session] in the mini-player bar, disposing any
  /// previous session cleanly.
  void minimize(MiniPlayerSession session) {
    final previous = _activeController;
    _activeController = session.controller;
    if (previous != null && !identical(previous, session.controller)) {
      unawaited(previous.dispose());
    }
    state = session;
  }

  /// Transfers controller ownership back to `PlayerScreen` if [episodeId]
  /// matches the active mini-player session, avoiding reload/buffering.
  VideoPlayerController? takeControllerForEpisode(String episodeId) {
    final session = state;
    if (session == null || session.episodeId != episodeId) return null;
    _activeController = null;
    state = null;
    return session.controller;
  }

  /// Toggles play/pause on the active mini-player controller.
  Future<void> togglePlayPause() async {
    final session = state;
    if (session == null || !session.controller.value.isInitialized) return;
    if (session.controller.value.isPlaying) {
      await session.controller.pause();
    } else {
      await session.controller.play();
    }
  }

  /// Pauses playback when the app moves into the background (`paused`/`detached`).
  void pauseForBackground() {
    final session = state;
    if (session != null && session.controller.value.isPlaying) {
      unawaited(session.controller.pause());
    }
  }

  /// Closes the mini-player and disposes its controller.
  void close() {
    final controller = _activeController;
    _activeController = null;
    state = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
  }
}

final miniPlayerProvider =
    NotifierProvider<MiniPlayerNotifier, MiniPlayerSession?>(
  MiniPlayerNotifier.new,
);
