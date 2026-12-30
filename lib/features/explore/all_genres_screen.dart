import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Dedicated Genre directory screen separated from Jelajah (`/genres`).
class AllGenresScreen extends ConsumerStatefulWidget {
  const AllGenresScreen({super.key});

  @override
  ConsumerState<AllGenresScreen> createState() => _AllGenresScreenState();
}

class _AllGenresScreenState extends ConsumerState<AllGenresScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<GenreItem> _genres = const <GenreItem>[];
  String _query = '';
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadGenres();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadGenres({bool forceRefresh = false}) async {
    if (_genres.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final genres = await ref
          .read(animeRepositoryProvider)
          .getGenres(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _genres = genres;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat daftar genre.';
      setState(() {
        _isLoading = false;
        _errorMessage = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lower = _query.trim().toLowerCase();
    final filtered = lower.isEmpty
        ? _genres
        : _genres
            .where((g) => g.title.toLowerCase().contains(lower))
            .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Semua Genre'),
      ),
      body: RefreshIndicator(
        color: AppColors.accentCue,
        backgroundColor: AppColors.surface,
        onRefresh: () => _loadGenres(forceRefresh: true),
        child: _isLoading && _genres.isEmpty
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
            : (_errorMessage != null && _genres.isEmpty)
                ? AppErrorView(
                    title: 'Gagal Memuat Genre',
                    message: _errorMessage!,
                    onRetry: () => _loadGenres(forceRefresh: true),
                  )
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: TextField(
                          controller: _searchController,
                          onChanged: (v) => setState(() => _query = v),
                          decoration: InputDecoration(
                            hintText: 'Cari genre...',
                            isDense: true,
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            suffixIcon: _query.isEmpty
                                ? null
                                : IconButton(
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _query = '');
                                    },
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                  ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: filtered.isEmpty
                            ? const AppEmptyView(
                                title: 'Genre Tidak Ditemukan',
                                message: 'Coba kata kunci lain.',
                                icon: Icons.category_outlined,
                              )
                            : GridView.builder(
                                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                                itemCount: filtered.length,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  mainAxisSpacing: 10,
                                  crossAxisSpacing: 10,
                                  childAspectRatio: 2.8,
                                ),
                                itemBuilder: (context, index) {
                                  final genre = filtered[index];
                                  return Material(
                                    color: AppColors.surface,
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: AppRadii.borderMd,
                                      side: BorderSide(color: AppColors.border),
                                    ),
                                    child: InkWell(
                                      borderRadius: AppRadii.borderMd,
                                      onTap: () {
                                        final id =
                                            Uri.encodeComponent(genre.genreId);
                                        final title =
                                            Uri.encodeComponent(genre.title);
                                        context.push('/genre/$id?title=$title');
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 3,
                                              height: 22,
                                              decoration: BoxDecoration(
                                                color: AppColors.accentCue
                                                    .withValues(alpha: 0.85),
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                genre.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleSmall,
                                              ),
                                            ),
                                            const Icon(
                                              Icons.chevron_right_rounded,
                                              size: 18,
                                              color: AppColors.textMuted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
