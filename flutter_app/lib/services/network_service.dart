import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:io';

class NetworkService {
  static const _channel = MethodChannel('com.neteyeai.neteye_ai/network');

  /// Fetches real-time signal strength (dBm) and level (0-4) from Android.
  /// Returns null on iOS or if unavailable.
  Future<Map<String, dynamic>?> getSignalData() async {
    if (!Platform.isAndroid) return null;

    try {
      final Map<dynamic, dynamic>? result = await _channel.invokeMethod(
        'getSignalStrength',
      );
      if (result != null) {
        return Map<String, dynamic>.from(result);
      }
    } on PlatformException catch (e) {
      debugPrint("Failed to get signal strength: '${e.message}'.");
    }
    return null;
  }

  /// Fetches the network type (e.g., 4G, 5G) using native code on Android.
  Future<String> getNetworkType() async {
    if (Platform.isAndroid) {
      try {
        final String type = await _channel.invokeMethod('getNetworkType');
        return type;
      } on PlatformException catch (e) {
        debugPrint("Failed to get network type: '${e.message}'.");
      }
    }
    return "Unavailable";
  }

  /// Fetches raw cellular telemetry including RSRP, RSRQ, and SINR.
  Future<Map<String, dynamic>?> getRawTelemetry() async {
    if (!Platform.isAndroid) return null;
    try {
      final Map<dynamic, dynamic>? result = await _channel.invokeMethod('getRawTelemetry');
      if (result != null) {
        return Map<String, dynamic>.from(result);
      }
    } on PlatformException catch (e) {
      debugPrint("Failed to get raw telemetry: '${e.message}'.");
    }
    return null;
  }
}
