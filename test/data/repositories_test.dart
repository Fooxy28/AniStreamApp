import 'package:anistream_app/core/network/animeverse_client.dart';
import 'package:anistream_app/core/network/memory_ttl_cache.dart';
import 'package:anistream_app/data/repositories/anime_repository.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler = Future<Map<String, dynamic>> Function(
  String path,
  Map<String, dynamic>? query,
);

class _FakeAnimeVerseClient extends AnimeVerseClient {
  _FakeAnimeVerseClient(this.handler) : super(store: InMemorySessionStore());

  final _Handler handler;
  final List<({String path, Map<String, dynamic>? query})> calls =
      <({String path, Map<String, dynamic>? query})>[];

  @override
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) {
    calls.add((path: path, query: queryParameters));
    return handler(path, queryParameters);
  }
}

Map<String, dynamic> _ok(dynamic data) => <String, dynamic>{
      'success': true,
      'data': data,
      'timestamp': 1798215390,
    };

Map<String, dynamic> _ongoing(String slug, String title) => <String, dynamic>{
      'id': 1,
      'url': '$slug/',
      'judul': title,
      'cover': 'https://cdn/$slug.jpg',
      'last_ch': 'Ep 12',
      'last_up': 'Baru di Upload',
    };

Map<String, dynamic> _fullItem(String slug, String title) => <String, dynamic>{
      'id': 2,
      'url': slug,
      'judul': title,
      'cover': 'https://cdn/$slug.jpg',
      'score': '8.14',
      'type': 'TV',
      'status': 'Completed',
      'total_episode': 170,
      'rilis': '03 Oktober 2017',
      'studio': 'Studio Pierrot',
      'genre': <String>['Action', 'Fantasy'],
      'related': <Map<String, dynamic>>[],
    };

final Map<String, dynamic> _blackCloverDetail = <String, dynamic>{
  'id': 153308,
  'url': 'black-clover',
  'judul': 'Black Clover',
  'cover': 'https://cdn/black-clover.jpg',
  'titleAlt': 'Black Clover',
  'score': '8.14',
  'type': 'TV',
  'status': 'Completed',
  'total_episode': 2,
  'rilis': '03 Oktober 2017',
  'studio': 'Studio Pierrot',
  'sinopsis': 'Aster dan Yuno berebut gelar Kaisar Sihir.',
  'genre': <String>['Action', 'Fantasy'],
  'episodes': <Map<String, dynamic>>[
    <String, dynamic>{'id': 148630, 'episode': '1', 'url': 'al-153308-1'},
    <String, dynamic>{'id': 148631, 'episode': '2', 'url': 'al-153308-2'},
  ],
  'related': <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 154261,
      'url': 'blk-clver-s2-sub-indo',
      'judul': 'Black Clover Season 2',
      'cover': 'https://cdn/bc2.jpg',
    },
  ],
};

final Map<String, dynamic> _episodeJson = <String, dynamic>{
  'id': 148631,
  'series_id': 153308,
  'episode': '2',
  'url': 'al-153308-2',
  'time_update': '1791482415',
  'series': <String, dynamic>{
    'id': 153308,
    'url': 'black-clover/',
    'judul': 'Black Clover',
    'cover': 'https://cdn/black-clover.jpg',
  },
  'stream': <Map<String, dynamic>>[
    <String, dynamic>{
      'reso': '480p',
      'video_data': <Map<String, dynamic>>[
        <String, dynamic>{
          'provide': 871,
          'reso': '480p',
          'data': 'https://storage.animekita.org/ro/480.mp4',
        },
      ],
    },
    <String, dynamic>{
      'reso': '720p',
      'video_data': <Map<String, dynamic>>[
        <String, dynamic>{
          'provide': 99,
          'reso': '720p',
          'data': 'https://pixeldrain.com/api/file/720?download',
        },
        <String, dynamic>{
          'provide': 871,
          'reso': '720p',
          'data': 'https://storage.animekita.org/ro/720.mp4',
        },
      ],
    },
  ],
};

void main() {
  group('AnimeRepository (AnimeLovers API)', () {
    late _FakeAnimeVerseClient client;
    late AnimeRepository repository;
    late _Handler handler;

    setUp(() {
      handler = (path, query) async => _ok(<dynamic>[]);
      client = _FakeAnimeVerseClient((path, query) => handler(path, query));
      repository = AnimeRepository(client: client, cache: MemoryTtlCache());
    });

    test('getHome fetches all four sections in parallel and caches', () async {
      handler = (path, query) async {
        switch (path) {
          case '/api/v1/series/ongoing':
            return _ok(<Map<String, dynamic>>[
              _ongoing('frieren-sub-indo', 'Sousou no Frieren'),
            ]);
          case '/api/v1/series/trending':
            return _ok(<Map<String, dynamic>>[
              _fullItem('black-clover', 'Black Clover'),
            ]);
          case '/api/v1/series/movie':
            return _ok(<Map<String, dynamic>>[
              <String, dynamic>{
                'url': 'kizumonogatari-i',
                'judul': 'Kizumonogatari I',
                'cover': 'https://cdn/kizu.jpg',
                'last_ch': 'Full Movie',
                'last_up': 'Baru di Upload',
              },
            ]);
          case '/api/v1/series/recommendation':
            return _ok(<Map<String, dynamic>>[
              _fullItem('wotaku', 'Wotaku ni Koi wa Muzukashii'),
            ]);
        }
        return _ok(<dynamic>[]);
      };

      final home = await repository.getHome();
      expect(home.ongoing.single.animeId, 'frieren-sub-indo');
      expect(home.ongoing.single.episodes, '12');
      expect(home.ongoing.single.latestReleaseDate, 'Baru di Upload');
      expect(home.trending.single.title, 'Black Clover');
      expect(home.trending.single.score, '8.14');
      expect(home.movies.single.animeId, 'kizumonogatari-i');
      expect(home.movies.single.episodes, isNull);
      expect(home.recommendations.single.animeId, 'wotaku');

      final callsAfterFirst = client.calls.length;
      expect(callsAfterFirst, 4);

      await repository.getHome();
      expect(client.calls.length, callsAfterFirst);

      await repository.getHome(forceRefresh: true);
      expect(client.calls.length, callsAfterFirst + 4);
    });

    test('getOngoingAnime parses page and infers hasNextPage', () async {
      handler = (path, query) async => _ok(
            List<Map<String, dynamic>>.generate(
              10,
              (i) => _ongoing('series-$i', 'Series $i'),
            ),
          );

      final page = await repository.getOngoingAnime(page: 2);
      expect(page.items, hasLength(10));
      expect(page.pagination.currentPage, 2);
      expect(page.pagination.hasPrevPage, isTrue);
      expect(page.pagination.hasNextPage, isTrue);
      expect(client.calls.single.path, '/api/v1/series/ongoing');
      expect(client.calls.single.query, <String, dynamic>{'page': 2});
    });

    test('getCompleteAnime uses status=Completed filter', () async {
      handler = (path, query) async => _ok(<Map<String, dynamic>>[
            _fullItem('black-clover', 'Black Clover'),
          ]);

      final page = await repository.getCompleteAnime(page: 1);
      expect(page.items.single.episodes, '170');
      expect(page.pagination.hasNextPage, isFalse);
      expect(client.calls.single.path, '/api/v1/series');
      expect(
        client.calls.single.query,
        <String, dynamic>{'status': 'Completed', 'page': 1},
      );
    });

    test('searchAnime sends search/page and parses paginated results', () async {
      handler = (path, query) async => _ok(
            List<Map<String, dynamic>>.generate(
              10,
              (i) => _fullItem('black-$i', 'Black $i'),
            ),
          );

      final result = await repository.searchAnime('black', page: 2);
      expect(result.items, hasLength(10));
      expect(result.items.first.genres.first.title, 'Action');
      expect(result.pagination.currentPage, 2);
      expect(result.pagination.hasNextPage, isTrue);
      expect(client.calls.single.path, '/api/v1/series');
      expect(
        client.calls.single.query,
        <String, dynamic>{'search': 'black', 'page': 2},
      );
    });

    test('searchAnime on an empty query returns empty without network', () async {
      final result = await repository.searchAnime('   ');
      expect(result.items, isEmpty);
      expect(result.pagination.hasNextPage, isFalse);
      expect(client.calls, isEmpty);
    });

    test('getCatalogList hits /series/{category} with page', () async {
      handler = (path, query) async =>
          _ok(<Map<String, dynamic>>[_fullItem('movie-1', 'Movie 1')]);

      final result = await repository.getCatalogList('movie', page: 3);
      expect(result.items.single.animeId, 'movie-1');
      expect(client.calls.single.path, '/api/v1/series/movie');
      expect(client.calls.single.query, <String, dynamic>{'page': 3});
    });

    test('getAnimeDetail maps genres, episodes, synopsis, and related', () async {
      handler = (path, query) async => _ok(_blackCloverDetail);

      final detail = await repository.getAnimeDetail('black-clover/');
      expect(detail.animeId, 'black-clover');
      expect(detail.title, 'Black Clover');
      expect(detail.episodes, '2');
      expect(detail.studios, 'Studio Pierrot');
      expect(detail.aired, '03 Oktober 2017');
      expect(detail.genres.map((g) => g.title), <String>['Action', 'Fantasy']);
      expect(detail.synopsisText, contains('Kaisar Sihir'));
      expect(detail.episodeList, hasLength(2));
      expect(detail.episodeList.first.episodeId, '148630');
      expect(detail.episodeList.first.title, 'Episode 1');
      expect(detail.episodeList.first.normalizedLabel, 'Episode 1');
      expect(detail.recommendedAnimeList.single.animeId, 'blk-clver-s2-sub-indo');
      expect(client.calls.single.path, '/api/v1/series/black-clover');
    });

    test('getEpisodeDetail combines stream groups with series navigation',
        () async {
      handler = (path, query) async {
        if (path == '/api/v1/episodes/148631') return _ok(_episodeJson);
        if (path == '/api/v1/series/black-clover') {
          return _ok(_blackCloverDetail);
        }
        return _ok(<dynamic>[]);
      };

      final episode = await repository.getEpisodeDetail('148631');
      expect(episode.episodeId, '148631');
      expect(episode.animeId, 'black-clover');
      expect(episode.title, 'Black Clover Episode 2');
      expect(episode.normalizedLabel, 'Episode 2');
      expect(episode.defaultStreamingUrl,
          'https://storage.animekita.org/ro/720.mp4');
      expect(episode.serverQualities.map((q) => q.title), <String>['480p', '720p']);
      expect(
        episode.serverQualities.last.serverList.map((m) => m.title),
        <String>['Server 1', 'Server 2'],
      );
      // Optimal provider (871 AnimeKita) is ranked as Server 1 before Pixeldrain (99).
      expect(
        episode.serverQualities.last.serverList.first.serverId,
        'https://storage.animekita.org/ro/720.mp4',
      );
      expect(
        episode.serverQualities.last.serverList.last.serverId,
        'https://pixeldrain.com/api/file/720',
      );
      expect(
        episode.downloadQualities.last.urls.first.url,
        'https://storage.animekita.org/ro/720.mp4',
      );
      expect(
        episode.downloadQualities.last.urls.last.url,
        'https://pixeldrain.com/api/file/720?download',
      );
      expect(episode.downloadQualities.last.urls, hasLength(2));
      expect(episode.hasPrevEpisode, isTrue);
      expect(episode.prevEpisode?.episodeId, '148630');
      expect(episode.hasPrevEpisode, isTrue);
      expect(episode.hasNextEpisode, isFalse);
      expect(episode.nextEpisode, isNull);
      expect(episode.episodeList, hasLength(2));
      expect(episode.type, 'TV');
      expect(episode.genres.first.title, 'Action');
      expect(episode.releaseTime, isNotNull);
    });

    test('getGenres aggregates unique sorted genres from series payloads',
        () async {
      handler = (path, query) async => _ok(<Map<String, dynamic>>[
            _fullItem('a', 'A')..['genre'] = <String>['Fantasy', 'Action'],
            _fullItem('b', 'B')..['genre'] = <String>['Slice of Life'],
          ]);

      final genres = await repository.getGenres();
      expect(
        genres.map((g) => g.title).toList(),
        <String>['Action', 'Fantasy', 'Slice of Life'],
      );
      expect(genres.first.genreId, 'action');
      expect(client.calls, hasLength(4));
    });

    test('getGenreAnime resolves a genre slug to its display name', () async {
      handler = (path, query) async {
        if (path == '/api/v1/series' && query?['genre'] != null) {
          return _ok(<Map<String, dynamic>>[
            _fullItem('slice-1', 'Slice Anime')
              ..['genre'] = <String>['Slice of Life'],
          ]);
        }
        return _ok(<Map<String, dynamic>>[
          _fullItem('a', 'A')..['genre'] = <String>['Slice of Life'],
        ]);
      };

      final result = await repository.getGenreAnime('slice-of-life', page: 1);
      expect(result.items.single.animeId, 'slice-1');
      final genreCall = client.calls.last;
      expect(genreCall.path, '/api/v1/series');
      expect(genreCall.query?['genre'], 'Slice of Life');
      expect(genreCall.query?['page'], 1);
    });

    test('getServerUrl returns direct MP4 URLs without network', () async {
      const url = 'https://storage.animekita.org/ro/abc-123.mp4';
      expect(await repository.getServerUrl(url), url);
      expect(client.calls, isEmpty);
      expect(
        () => repository.getServerUrl('not-a-url'),
        throwsA(isA<Exception>()),
      );
    });
  });
}
