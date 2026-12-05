import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/network_measurement.dart';
import '../models/prediction_response.dart';
import '../utils/constants.dart';

class ApiService {
  final String baseUrl;

  ApiService({String? baseUrl})
      : baseUrl = AppConstants.normalizeBaseUrl(
          baseUrl ?? AppConstants.apiBaseUrl,
        );

  Future<PredictionResponse?> getPrediction({
    required List<NetworkMeasurement> sequence,
    required double targetLat,
    required double targetLng,
    required double targetDistanceKm,
    required double targetBearing,
  }) async {
    if (sequence.length != 10) {
      debugPrint('Prediction requires exactly 10 measurements.');
      return null;
    }

    final url = Uri.parse('$baseUrl/predict');

    try {
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'sequence': sequence.map((m) => m.toJson()).toList(),
              'target_latitude': targetLat,
              'target_longitude': targetLng,
              'target_distance_km': targetDistanceKm,
              'target_bearing': targetBearing,
            }),
          )
          .timeout(const Duration(seconds: 60));

      if (response.statusCode == 200) {
        return PredictionResponse.fromJson(jsonDecode(response.body));
      } else {
        debugPrint('API Error: ${response.statusCode} - ${response.body}');
        return null;
      }
    } catch (e) {
      debugPrint('API Connection Exception: $e');
      return null;
    }
  }

  Future<bool> checkHealth() async {
    final url = Uri.parse('$baseUrl/health');
    try {
      final response = await http.get(url).timeout(const Duration(seconds: 60));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getOSRMRoute(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) async {
    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/$startLng,$startLat;$endLng,$endLat?overview=full&geometries=polyline',
    );
    try {
      final response = await http.get(url).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['routes'] != null && data['routes'].isNotEmpty) {
          return data['routes'][0]['geometry'] as String;
        }
      }
    } catch (e) {
      debugPrint('OSRM Error: $e');
    }
    return null;
  }

  Future<JsonMap?> getOSRMRouteDetails(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) async {
    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/$startLng,$startLat;$endLng,$endLat?overview=full&steps=true&geometries=polyline',
    );
    try {
      final response = await http.get(url).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      if (data['routes'] == null || data['routes'].isEmpty) return null;

      final route = Map<String, dynamic>.from(data['routes'][0]);
      final String? geometry = route['geometry'] as String?;
      final double distance = route['distance'] is num
          ? (route['distance'] as num).toDouble()
          : 0.0;
      final double duration = route['duration'] is num
          ? (route['duration'] as num).toDouble()
          : 0.0;
      final List<dynamic> legs = route['legs'] is List
          ? route['legs'] as List<dynamic>
          : [];
      final List<JsonMap> steps = [];

      for (final leg in legs) {
        if (leg is! Map) continue;
        final legSteps = leg['steps'];
        if (legSteps is! List) continue;
        for (final step in legSteps) {
          if (step is Map) steps.add(Map<String, dynamic>.from(step));
        }
      }

      if (geometry == null || geometry.isEmpty) return null;

      return {
        'geometry': geometry,
        'distance': distance,
        'duration': duration,
        'steps': steps,
      };
    } catch (e) {
      debugPrint('OSRM Navigation Exception: $e');
      return null;
    }
  }
}