import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../data/providers/app_providers.dart';
import '../../data/providers/download_provider.dart';

const List<String> _kResolutions = <String>['360p', '480p', '720p', '1080p'];
const List<int> _kSeekSeconds = <int>[5, 10, 15, 30];

/// Settings screen (`/settings`) for Auto Skip Intro/Outro, playback defaults,
/// download preferences, cache, and storage management.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final totalDownloadBytes = ref.watch(
      downloadsProvider.select((s) => s.totalCompletedBytes),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengaturan'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
        children: [
          const _SettingsSectionTitle('Pemutaran & Skip Otomatis'),
          _SettingsCard(
            children: [
              SwitchListTile(
                title: const Text('Auto Skip Intro'),
                subtitle: const Text(
                  'Lewati pembukaan secara otomatis jika timestamp intro tersedia dari server.',
                ),
                value: settings.autoSkipIntro,
                onChanged: notifier.toggleAutoSkipIntro,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Auto Skip Outro'),
                subtitle: const Text(
                  'Hitung mundur 3 detik lalu lanjut otomatis ke episode berikutnya saat outro.',
                ),
                value: settings.autoSkipOutro,
                onChanged: notifier.toggleAutoSkipOutro,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Estimasi Skip Intro/Outro'),
                subtitle: const Text(
                  'Tampilkan tombol Lewati Intro (+85d) & Outro meski server belum punya timestamp.',
                ),
                value: settings.useEstimatedSkipTimes,
                onChanged: notifier.toggleUseEstimatedSkipTimes,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Auto-Play Episode Berikutnya'),
                subtitle: const Text(
                  'Putar otomatis episode selanjutnya saat episode selesai.',
                ),
                value: settings.autoPlayNextEpisode,
                onChanged: notifier.toggleAutoPlayNext,
              ),
            ],
          ),
          const SizedBox(height: 18),
          const _SettingsSectionTitle('Kontrol & Kualitas Video'),
          _SettingsCard(
            children: [
              _ChoiceTile<int>(
                title: 'Durasi Double-Tap Skip',
                value: settings.doubleTapSeekSeconds,
                options: _kSeekSeconds,
                labelOf: (v) => '${v}d',
                onSelected: notifier.setDoubleTapSeekSeconds,
              ),
              const Divider(height: 1),
              _ChoiceTile<String>(
                title: 'Resolusi Default Streaming',
                value: settings.defaultStreamResolution,
                options: _kResolutions,
                labelOf: (v) => v,
                onSelected: notifier.setDefaultStreamResolution,
              ),
            ],
          ),
          const SizedBox(height: 18),
          const _SettingsSectionTitle('Download Offline'),
          _SettingsCard(
            children: [
              _ChoiceTile<String>(
                title: 'Resolusi Default Download',
                value: settings.defaultDownloadResolution,
                options: _kResolutions,
                labelOf: (v) => v,
                onSelected: notifier.setDefaultDownloadResolution,
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Download Hanya via Wi-Fi'),
                subtitle: const Text(
                  'Cegah unduhan memakai kuota seluler.',
                ),
                value: settings.downloadWifiOnly,
                onChanged: notifier.toggleDownloadWifiOnly,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.delete_forever_outlined,
                  color: AppColors.accentText,
                ),
                title: const Text('Hapus Semua Download'),
                subtitle: Text(
                  'Penyimpanan offline saat ini: ${formatBytes(totalDownloadBytes)}',
                ),
                onTap: totalDownloadBytes == 0
                    ? null
                    : () => _confirmDeleteAllDownloads(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const _SettingsSectionTitle('Penyimpanan & Aplikasi'),
          _SettingsCard(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.cleaning_services_outlined,
                  color: AppColors.textMuted,
                ),
                title: const Text('Bersihkan Cache Gambar & Data'),
                subtitle: const Text('Memperbarui katalog & mengosongkan RAM gambar.'),
                onTap: () {
                  ref.read(memoryCacheProvider).clear();
                  PaintingBinding.instance.imageCache
                    ..clear()
                    ..clearLiveImages();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Cache berhasil dibersihkan.')),
                  );
                },
              ),
              const Divider(height: 1),
              const ListTile(
                leading: Icon(
                  Icons.info_outline_rounded,
                  color: AppColors.textMuted,
                ),
                title: Text('Versi Aplikasi'),
                trailing: Text(
                  'v2.2.0',
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteAllDownloads(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Hapus Semua Download?'),
        content: const Text(
          'Semua episode yang sudah diunduh ke aplikasi akan dihapus permanen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Hapus Semua'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(downloadsProvider.notifier).deleteAll();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Semua unduhan telah dihapus.')),
      );
    }
  }
}

class _SettingsSectionTitle extends StatelessWidget {
  const _SettingsSectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: AppColors.accentText,
            ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadii.borderMd,
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _ChoiceTile<T> extends StatelessWidget {
  const _ChoiceTile({
    required this.title,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onSelected,
  });

  final String title;
  final T value;
  final List<T> options;
  final String Function(T) labelOf;
  final Future<void> Function(T) onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: options.map((opt) {
              return ChoiceChip(
                label: Text(labelOf(opt)),
                selected: opt == value,
                showCheckmark: false,
                onSelected: (_) => onSelected(opt),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}
