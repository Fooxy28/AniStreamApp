import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'poster_image.dart';

/// Reusable dark-cinema vertical anime poster card (2:3 aspect ratio).
class AnimePosterCard extends StatelessWidget {
  const AnimePosterCard({
    super.key,
    required this.title,
    required this.posterUrl,
    this.onTap,
    this.topLeftBadge,
    this.topRightBadge,
    this.subtitle,
    this.topLeftBadgeAccent = false,
  });

  final String title;
  final String? posterUrl;
  final VoidCallback? onTap;
  final String? topLeftBadge;
  final String? topRightBadge;
  final String? subtitle;
  final bool topLeftBadgeAccent;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.borderMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.elevated,
                  borderRadius: AppRadii.borderMd,
                  border: Border.all(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PosterImage(
                      imageUrl: posterUrl,
                      borderRadius: BorderRadius.zero,
                      memCacheWidth: 360,
                    ),
                    if (topLeftBadge != null && topLeftBadge!.isNotEmpty)
                      Positioned(
                        top: 6,
                        left: 6,
                        right: 6,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: _PosterBadge(
                            label: topLeftBadge!,
                            accent: topLeftBadgeAccent,
                          ),
                        ),
                      ),
                    if (topRightBadge != null && topRightBadge!.isNotEmpty) ...[
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 44,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Color(0xB8000000),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Placed at bottom-right to prevent collision with status badge on 3-column mobile cards.
                      Positioned(
                        bottom: 6,
                        left: 6,
                        right: 6,
                        child: Align(
                          alignment: Alignment.bottomRight,
                          child: _PosterBadge(
                            label: topRightBadge!,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelLarge?.copyWith(
                fontSize: 12.5,
                height: 1.3,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PosterBadge extends StatelessWidget {
  const _PosterBadge({
    required this.label,
    this.accent = false,
  });

  final String label;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: accent ? AppColors.accent : AppColors.scrim,
        borderRadius: AppRadii.borderSm,
        border: Border.all(
          color: accent ? AppColors.accentCue : AppColors.borderStrong,
          width: 0.75,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.onAccent,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
      ),
    );
  }
}
