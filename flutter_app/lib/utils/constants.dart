import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

typedef JsonMap = Map<String, dynamic>;

class AppConstants {
  static const String maptilerKey = String.fromEnvironment('MAPTILER_API_KEY');
  static const String telemetryApiKey =
      String.fromEnvironment('TELEMETRY_API_KEY');
  static const String _rawApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL', // keep whatever key name is already on line 12
    defaultValue: 'https://neteyeai-backend.onrender.com',
  );

  static String get apiBaseUrl {
    final url = normalizeBaseUrl(_rawApiBaseUrl);
    if (kDebugMode) {
      debugPrint('CONFIG_DIAG: Active API Base URL: $url');
    }
    return url;
  }

  static String normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static String get mapStyleUrl {
    final keyPresent = maptilerKey.isNotEmpty;
    final keyLength = maptilerKey.length;
    final keyHash = keyPresent
        ? sha256.convert(utf8.encode(maptilerKey)).toString().substring(0, 8)
        : "N/A";

    debugPrint(
      'OFFLINE_DIAG: Key Present: $keyPresent, Length: $keyLength, Hash:$keyHash',
    );

    if (maptilerKey.isEmpty) {
      return "https://demotiles.maplibre.org/style.json";
    }

    final url =
        "https://api.maptiler.com/maps/streets-v2/style.json?key=$maptilerKey";
    debugPrint(
      'OFFLINE_DIAG: Style URL: https://api.maptiler.com/maps/streets-v2/style.json?key=[HIDDEN]',
    );
    return url;
  }

  static bool get hasValidKey => maptilerKey.isNotEmpty;
  static bool get hasTelemetryKey => telemetryApiKey.isNotEmpty;
}