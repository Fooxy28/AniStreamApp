import 'package:material_ui/material_ui.dart';

/// Dark cinema color tokens for AniStreamApp.
abstract final class AppColors {
  // Surfaces & Canvas
  static const Color canvas = Color(0xFF111113);
  static const Color surface = Color(0xFF19191D);
  static const Color elevated = Color(0xFF222228);

  // Borders
  static const Color border = Color(0xFF2A2A32);
  static const Color borderStrong = Color(0xFF3E3E4A);

  // Vermilion Accents
  static const Color accent = Color(0xFFC62828);
  static const Color accentDark = Color(0xFFB71C1C);
  static const Color accentText = Color(0xFFF0544F);
  static const Color accentCue = Color(0xFFE53935);

  // Typography
  static const Color textPrimary = Color(0xFFF4F2EE);
  static const Color textMuted = Color(0xFFA8A5B0);
  static const Color onAccent = Color(0xFFFFFFFF);

  // Utility / Skeleton / Scrim
  static const Color shimmerBase = Color(0xFF1D1D23);
  static const Color shimmerHighlight = Color(0xFF2B2B34);
  static const Color scrim = Color(0xCC111113);
}
