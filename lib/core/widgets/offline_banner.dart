import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers/app_providers.dart';
import '../theme/app_colors.dart';

/// Compact banner displayed when internet drops mid-session, letting the user
/// jump quickly to offline Downloads or retry connectivity.
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({
    super.key,
    required this.onOpenDownloads,
  });

  final VoidCallback onOpenDownloads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOnline = ref.watch(connectivityProvider);
    if (isOnline) return const SizedBox.shrink();

    return Material(
      color: const Color(0xFF2C1618),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.accentCue, width: 0.8),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 16,
              color: AppColors.accentText,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Tidak ada koneksi internet',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () => ref.read(connectivityProvider.notifier).refresh(),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Coba', style: TextStyle(fontSize: 12)),
            ),
            const SizedBox(width: 4),
            FilledButton(
              onPressed: onOpenDownloads,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Download', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
      ),
    );
  }
}
