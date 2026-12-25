// ignore_for_file: avoid_print
import 'package:anistream_app/core/network/animeverse_client.dart';
import 'package:anistream_app/core/network/memory_ttl_cache.dart';
import 'package:anistream_app/data/repositories/anime_repository.dart';

Future<void> main() async {
  final repo = AnimeRepository(
    client: AnimeVerseClient(store: InMemorySessionStore()),
    cache: MemoryTtlCache(),
  );

  final home = await repo.getHome();
  print('home.ongoing=${home.ongoing.length} first=${home.ongoing.first.title} ep=${home.ongoing.first.episodes}');
  print('home.trending=${home.trending.length} first=${home.trending.first.title} score=${home.trending.first.score}');
  print('home.movies=${home.movies.length} first=${home.movies.first.title}');
  print('home.recommendations=${home.recommendations.length} first=${home.recommendations.first.title}');

  final search = await repo.searchAnime('black', page: 1);
  print('search=${search.items.length} titles=${search.items.take(4).map((e) => e.title).toList()} hasNext=${search.pagination.hasNextPage}');

  final detail = await repo.getAnimeDetail('black-clover');
  print('detail=${detail.title} episodes=${detail.episodeList.length} genres=${detail.genres.map((g) => g.title).toList()} related=${detail.recommendedAnimeList.length}');
  print('detail.ep1 id=${detail.episodeList.first.episodeId} url=${detail.episodeList.first.episodeUrl} label=${detail.episodeList.first.normalizedLabel}');

  final ep = await repo.getEpisodeDetail('148630');
  print('episode title="${ep.title}" label=${ep.normalizedLabel} animeId=${ep.animeId}');
  print('default=${ep.defaultStreamingUrl}');
  print('qualities=${ep.serverQualities.map((q) => q.title).toList()}');
  for (final q in ep.serverQualities) {
    print('  ${q.title}: ${q.serverList.map((m) => '${m.title}=>${m.serverId}').join(' | ')}');
  }
  print('prev=${ep.prevEpisode?.episodeId} hasNext=${ep.hasNextEpisode} next=${ep.nextEpisode?.episodeId}');
  print('episodes=${ep.episodeList.length} type=${ep.type} genres=${ep.genres.map((g) => g.title).toList()}');

  final genres = await repo.getGenres();
  print('genres=${genres.length} first=${genres.take(8).map((g) => g.title).toList()}');
  final action = await repo.getGenreAnime(genres.first.genreId, page: 1);
  print('genre ${genres.first.genreId} -> ${action.items.length} first=${action.items.first.title}');

  final catalog = await repo.getCatalogList('movie', page: 1);
  print('movie catalog=${catalog.items.length} first=${catalog.items.first.title}');

  final completed = await repo.getCompleteAnime(page: 1);
  print('completed=${completed.items.length} first=${completed.items.first.title} hasNext=${completed.pagination.hasNextPage}');
}
