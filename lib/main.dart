import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/theme/app_colors.dart';
import 'data/providers/app_providers.dart';
import 'features/player/player_device_controls.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Bound decoded image memory cache to keep scrolling smooth on mobile devices.
  PaintingBinding.instance.imageCache
    ..maximumSize = 120
    ..maximumSizeBytes = 60 << 20;

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.surface,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);

  final results = await Future.wait<Object>(<Future<Object>>[
    SharedPreferences.getInstance(),
    PlayerDeviceControls.isOnline(),
  ]);
  final prefs = results[0] as SharedPreferences;
  final isOnline = results[1] as bool;

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: AniStreamApp(
        initialLocation: isOnline ? '/' : '/downloads',
      ),
    ),
  );
}
