import 'package:anistream_app/core/theme/app_theme.dart';
import 'package:anistream_app/core/widgets/anime_poster_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'AnimePosterCard avoids overflow and badge overlap on 360dp 3-column grid',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 101.3,
                height: 220.2,
                child: AnimePosterCard(
                  title: 'Spirit Circle Subtitle Indonesia Extra Long Title',
                  posterUrl: null,
                  subtitle: 'Baru di Upload',
                  topLeftBadge: 'Completed',
                  topRightBadge: '★ 8.28',
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);

      final statusRect = tester.getRect(find.text('Completed'));
      final scoreRect = tester.getRect(find.text('★ 8.28'));
      expect(statusRect.overlaps(scoreRect), isFalse);
    },
  );
}
