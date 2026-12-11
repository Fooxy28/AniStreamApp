import 'package:anistream_app/core/utils/anime_text_utils.dart';
import 'package:anistream_app/core/utils/defensive_json.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('defensive_json', () {
    test('parseEpisodesCount handles int, double, string, and null', () {
      expect(parseEpisodesCount(12), '12');
      expect(parseEpisodesCount(24.0), '24');
      expect(parseEpisodesCount(' 13 '), '13');
      expect(parseEpisodesCount('12 / 24'), '12 / 24');
      expect(parseEpisodesCount(''), isNull);
      expect(parseEpisodesCount('   '), isNull);
      expect(parseEpisodesCount('null'), isNull);
      expect(parseEpisodesCount(null), isNull);
    });

    test('readParagraphs supports paragraphs and paragraphList aliases', () {
      expect(
        readParagraphs(<String, dynamic>{
          'paragraphs': <String>['P1', '  ', 'P2'],
        }),
        <String>['P1', 'P2'],
      );
      expect(
        readParagraphs(<String, dynamic>{
          'paragraphList': <String>['Alias P1'],
        }),
        <String>['Alias P1'],
      );
    });

    test('readQualities supports qualities and qualityList aliases', () {
      expect(
        readQualities(<String, dynamic>{
          'qualities': <Map<String, dynamic>>[
            <String, dynamic>{'title': '720p'},
          ],
        }),
        hasLength(1),
      );
      expect(
        readQualities(<String, dynamic>{
          'qualityList': <Map<String, dynamic>>[
            <String, dynamic>{'title': '480p'},
            <String, dynamic>{'title': '360p'},
          ],
        }),
        hasLength(2),
      );
    });

    test('readUrls supports urls and urlList aliases', () {
      expect(
        readUrls(<String, dynamic>{
          'urls': <Map<String, dynamic>>[
            <String, dynamic>{'title': 'Filedon', 'url': 'https://a.test'},
          ],
        }),
        hasLength(1),
      );
      expect(
        readUrls(<String, dynamic>{
          'urlList': <Map<String, dynamic>>[
            <String, dynamic>{'title': 'GoFile', 'url': 'https://b.test'},
          ],
        }),
        hasLength(1),
      );
    });

    test('extractNestedUrl supports direct url and details.url', () {
      expect(
        extractNestedUrl(<String, dynamic>{'url': 'https://direct.test/embed'}),
        'https://direct.test/embed',
      );
      expect(
        extractNestedUrl(<String, dynamic>{
          'details': <String, dynamic>{'url': 'https://nested.test/embed'},
        }),
        'https://nested.test/embed',
      );
      expect(extractNestedUrl(<String, dynamic>{}), isNull);
    });
  });

  group('anime_text_utils', () {
    test('isBatchAnime detects [batch] in title and -batch in animeId', () {
      expect(isBatchAnime('One Piece [Batch] Sub Indo', 'one-piece'), isTrue);
      expect(isBatchAnime('One Piece [BATCH]', 'one-piece'), isTrue);
      expect(isBatchAnime('One Piece Sub Indo', 'one-piece-batch-sub-indo'), isTrue);
      expect(isBatchAnime('One Piece Sub Indo', 'ONE-PIECE-BATCH'), isTrue);
      expect(isBatchAnime('One Piece Subtitle Indonesia', '1piece-sub-indo'), isFalse);
      expect(isBatchAnime(null, null), isFalse);
    });

    test('normalizeEpisodeLabel extracts episode numbers from title or episodeId', () {
      expect(
        normalizeEpisodeLabel(
          'Hyouken no Majutsushi Season 2 Episode 10 Subtitle Indonesia',
          'hnmgsws-s2-episode-10-sub-indo',
        ),
        'Episode 10',
      );
      expect(
        normalizeEpisodeLabel('Anime XYZ Eps 12.5 Sub Indo', 'xyz-12-5'),
        'Episode 12.5',
      );
      expect(
        normalizeEpisodeLabel('Anime XYZ Ep 3', null),
        'Episode 3',
      );
      expect(
        normalizeEpisodeLabel('Special Title Only', 'anime-episode-7-sub-indo'),
        'Episode 7',
      );
      expect(
        normalizeEpisodeLabel('OVA Spesial Subtitle Indonesia', 'anime-ova'),
        'OVA Spesial',
      );
      expect(
        normalizeEpisodeLabel('', 'anime-ova-sub-indo'),
        'anime ova',
      );
      expect(normalizeEpisodeLabel(null, null), 'Episode');
    });
  });
}
