import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

const List<String> _kOrderedWeekdays = <String>[
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

/// Weekly anime release schedule tab with Indonesian day selector auto-focused
/// on today's weekday.
class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key});

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  List<ScheduleDay> _schedule = const <ScheduleDay>[];
  late String _selectedDay;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _selectedDay = _todayIndonesianWeekday();
    _loadSchedule();
  }

  String _todayIndonesianWeekday() {
    final weekday = DateTime.now().weekday; // 1 = Monday .. 7 = Sunday
    final index = (weekday - 1).clamp(0, _kOrderedWeekdays.length - 1);
    return _kOrderedWeekdays[index];
  }

  Future<void> _loadSchedule({bool forceRefresh = false}) async {
    if (!forceRefresh && _schedule.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final result = await ref
          .read(animeRepositoryProvider)
          .getSchedule(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _schedule = result;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat jadwal rilis. Silakan coba lagi.';
      if (_schedule.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = message;
        });
      }
    }
  }

  List<String> _availableDayLabels() {
    final labels = <String>[..._kOrderedWeekdays];
    final knownLower = labels.map((d) => d.toLowerCase()).toSet();
    for (final day in _schedule) {
      final trimmed = day.day.trim();
      if (trimmed.isNotEmpty && knownLower.add(trimmed.toLowerCase())) {
        labels.add(trimmed);
      }
    }
    return labels;
  }

  List<ScheduleAnimeItem> _itemsForSelectedDay() {
    final target = _selectedDay.toLowerCase();
    for (final entry in _schedule) {
      if (entry.day.trim().toLowerCase() == target) {
        return entry.animeList;
      }
    }
    return const <ScheduleAnimeItem>[];
  }

  int _columnsForWidth(double width) {
    if (width >= 720) return 5;
    if (width >= 540) return 4;
    if (width >= 340) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final dayLabels = _availableDayLabels();
    final todayLabel = _todayIndonesianWeekday();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Jadwal Rilis'),
        actions: [
          IconButton(
            tooltip: 'Cari anime',
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: AppColors.canvas,
            height: 52,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              scrollDirection: Axis.horizontal,
              itemCount: dayLabels.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final day = dayLabels[index];
                final isSelected =
                    day.toLowerCase() == _selectedDay.toLowerCase();
                final isToday = day.toLowerCase() == todayLabel.toLowerCase();
                return _DayTabChip(
                  label: day,
                  isSelected: isSelected,
                  isToday: isToday,
                  onTap: () {
                    setState(() {
                      _selectedDay = day;
                    });
                  },
                );
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.accentCue,
              backgroundColor: AppColors.surface,
              onRefresh: () => _loadSchedule(forceRefresh: true),
              child: _buildDayContent(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDayContent(BuildContext context) {
    if (_isLoading && _schedule.isEmpty) {
      return const PosterGridSkeleton(itemCount: 9);
    }

    if (_errorMessage != null && _schedule.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: AppErrorView(
              title: 'Gagal Memuat Jadwal',
              message: _errorMessage!,
              onRetry: () => _loadSchedule(forceRefresh: true),
            ),
          ),
        ],
      );
    }

    final items = _itemsForSelectedDay();
    if (items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: AppEmptyView(
              title: 'Tidak Ada Jadwal di Hari $_selectedDay',
              message:
                  'Belum ada anime terjadwal untuk hari ini. Coba cek hari lain.',
              icon: Icons.event_busy_outlined,
            ),
          ),
        ],
      );
    }

    final columns = _columnsForWidth(MediaQuery.sizeOf(context).width);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Text(
              '${items.length} anime tayang hari $_selectedDay',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = items[index];
                return AnimePosterCard(
                  title: item.title,
                  posterUrl: item.poster,
                  onTap: () => context.push('/anime/${item.animeId}'),
                );
              },
              childCount: items.length,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 16,
              childAspectRatio: 0.54,
            ),
          ),
        ),
      ],
    );
  }
}

class _DayTabChip extends StatelessWidget {
  const _DayTabChip({
    required this.label,
    required this.isSelected,
    required this.isToday,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? AppColors.accent : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.borderMd,
        side: BorderSide(
          color: isSelected
              ? AppColors.accentCue
              : (isToday ? AppColors.borderStrong : AppColors.border),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isToday) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.onAccent : AppColors.accentCue,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: isSelected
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
