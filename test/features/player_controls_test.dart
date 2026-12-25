import 'package:anistream_app/features/player/native_video_player.dart';
import 'package:anistream_app/features/player/player_device_controls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('formatVideoDuration', () {
    test('formats zero, negative, seconds, minutes, and hours', () {
      expect(formatVideoDuration(Duration.zero), '00:00');
      expect(formatVideoDuration(const Duration(seconds: -5)), '00:00');
      expect(formatVideoDuration(const Duration(seconds: 9)), '00:09');
      expect(formatVideoDuration(const Duration(minutes: 4, seconds: 5)), '04:05');
      expect(
        formatVideoDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('PlayerDeviceControls', () {
    test('falls back safely when native channel is unavailable', () async {
      expect(await PlayerDeviceControls.getBrightness(), 0.5);
      expect(await PlayerDeviceControls.getVolume(), 0.5);
      await PlayerDeviceControls.setBrightness(0.8);
      await PlayerDeviceControls.setVolume(0.3);
      await PlayerDeviceControls.resetBrightness();
      await PlayerDeviceControls.setKeepScreenOn(true);
      await PlayerDeviceControls.setKeepScreenOn(false);
    });
  });
}
