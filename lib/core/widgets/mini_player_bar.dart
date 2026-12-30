import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../data/providers/mini_player_provider.dart';
import '../theme/app_colors.dart';

/// Full-width YouTube-style bottom mini-player bar shown when video is minimized
/// (e.g. when tapping "Detail Anime" from `PlayerScreen`).
///
/// Rendered above `Navigator`/`Overlay` inside `MaterialApp.router.builder`, so
/// it intentionally avoids `Tooltip` / `RawTooltip` widgets that require an
/// `Overlay` ancestor.
class MiniPlayerBar extends ConsumerWidget {
  const MiniPlayerBar({
    super.key,
    required this.onExpand,
    this.bottomOffset = 0,
  });

  final void Function(MiniPlayerSession session) onExpand;
  final double bottomOffset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(miniPlayerProvider);
    if (session == null) return const SizedBox.shrink();

    final controller = session.controller;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomOffset),
      child: Material(
        color: AppColors.surface,
        elevation: 8,
        child: SizedBox(
          height: 65,
          child: Column(
            children: [
              SizedBox(
                height: 3,
                width: double.infinity,
                child: ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: controller,
                  builder: (context, value, _) {
                    final durMs = value.duration.inMilliseconds;
                    final posMs = value.position.inMilliseconds;
                    final progress =
                        durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
                    return LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      backgroundColor: AppColors.border,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.accentCue,
                      ),
                    );
                  },
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => onExpand(session),
                  child: Container(
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: AppColors.border, width: 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 110,
                          height: 62,
                          child: ColoredBox(
                            color: Colors.black,
                            child: controller.value.isInitialized
                                ? Center(
                                    child: AspectRatio(
                                      aspectRatio:
                                          controller.value.aspectRatio > 0
                                              ? controller.value.aspectRatio
                                              : 16 / 9,
                                      child: VideoPlayer(controller),
                                    ),
                                  )
                                : const Center(
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                session.animeTitle.isNotEmpty
                                    ? session.animeTitle
                                    : session.episodeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                session.episodeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: AppColors.textMuted,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        // No `tooltip` here: MiniPlayerBar lives above Overlay.
                        ValueListenableBuilder<VideoPlayerValue>(
                          valueListenable: controller,
                          builder: (context, value, _) {
                            return Semantics(
                              button: true,
                              label: value.isPlaying ? 'Jeda' : 'Putar',
                              child: IconButton(
                                onPressed: () => ref
                                    .read(miniPlayerProvider.notifier)
                                    .togglePlayPause(),
                                icon: Icon(
                                  value.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            );
                          },
                        ),
                        Semantics(
                          button: true,
                          label: 'Tutup pemutar mini',
                          child: IconButton(
                            onPressed: () =>
                                ref.read(miniPlayerProvider.notifier).close(),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppColors.textMuted,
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
      ),
    );
  }
}
