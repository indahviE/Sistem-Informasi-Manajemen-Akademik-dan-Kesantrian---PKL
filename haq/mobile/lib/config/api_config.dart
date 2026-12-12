import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;

class ApiConfig {
  ApiConfig._();

  // Bisa di-override saat build, contoh:
  // flutter run -d chrome --dart-define=API_URL=https://...
  static const String _envUrl = String.fromEnvironment('API_URL');

  // Server produksi (dipakai untuk APK dan build release).
  static const String _tunnelUrl = 'https://sim-pesantren-gamma.vercel.app';

  // Server lokal untuk pengembangan di Chrome.
  static const String _localWebUrl = 'http://localhost:3000';

  static String get baseUrl {
    if (_envUrl.isNotEmpty) return _envUrl;
    // Saat `flutter run -d chrome` (debug), pakai backend lokal.
    if (kIsWeb && !kReleaseMode) return _localWebUrl;
    return _tunnelUrl;
  }

  static const apiPrefix = '/api';
}