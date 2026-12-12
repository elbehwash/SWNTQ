/// Build-time settings. Override with --dart-define, e.g.
/// `flutter run --dart-define=API_BASE_URL=https://api.swntq.eg`.
class AppConfig {
  /// 10.0.2.2 is the host machine as seen from the Android emulator.
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8080');
}
