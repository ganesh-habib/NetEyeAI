import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import '../models/navigation_step.dart';
import '../services/api_service.dart';
import '../services/voice_navigation_service.dart';

class NavigationProvider with ChangeNotifier {
  final ApiService _apiService = ApiService();
  final VoiceNavigationService _voiceService = VoiceNavigationService();

  ml.LatLng? _destination;
  List<ml.LatLng> _routePoints = [];
  bool _isNavigationActive = false;

  List<NavigationStep> _navigationSteps = [];
  int _currentNavigationStepIndex = 0;
  double? _distanceToNextManeuverMeters;

  String? _errorMessage;

  ml.LatLng? _predictedNetworkZone;
  double? _distanceToPredictedZoneKm;
  double _targetBearing = 0.0;
  int _offRouteCount = 0;

  NavigationProvider() {
    _initVoice();
  }

  Future<void> _initVoice() async {
    await _voiceService.initialize();
    notifyListeners();
  }

  bool get isVoiceEnabled => _voiceService.isVoiceEnabled;

  Future<void> setVoiceEnabled(bool enabled) async {
    await _voiceService.toggleVoice(enabled);
    notifyListeners();
  }

  ml.LatLng? get destination => _destination;
  List<ml.LatLng> get routePoints => _routePoints;
  bool get isNavigationActive => _isNavigationActive;
  List<NavigationStep> get navigationSteps =>
      List.unmodifiable(_navigationSteps);
  NavigationStep? get currentNavigationStep =>
      _navigationSteps.isEmpty ||
          _currentNavigationStepIndex >= _navigationSteps.length
      ? null
      : _navigationSteps[_currentNavigationStepIndex];
  double? get distanceToNextManeuverMeters => _distanceToNextManeuverMeters;
  String? get errorMessage => _errorMessage;
  ml.LatLng? get predictedNetworkZone => _predictedNetworkZone;
  double? get distanceToPredictedZoneKm => _distanceToPredictedZoneKm;
  double get targetBearing => _targetBearing;

  Future<void> setDestination(
    ml.LatLng destination,
    ml.LatLng currentPos,
  ) async {
    _destination = destination;
    _isNavigationActive = true;
    _navigationSteps = [];
    _currentNavigationStepIndex = 0;
    _distanceToNextManeuverMeters = null;
    _offRouteCount = 0;
    notifyListeners();
    await fetchAndPersistRoute(currentPos, destination);
  }

  Future<void> fetchAndPersistRoute(ml.LatLng start, ml.LatLng end) async {
    try {
      final routeDetails = await _apiService.getOSRMRouteDetails(
        start.latitude,
        start.longitude,
        end.latitude,
        end.longitude,
      );
      if (routeDetails == null) {
        _errorMessage = 'Could not calculate route.';
        notifyListeners();
        return;
      }

      final polylineString = routeDetails['geometry'] as String?;
      if (polylineString == null || polylineString.isEmpty) return;

      final result = PolylinePoints.decodePolyline(polylineString);
      _routePoints = result
          .map((p) => ml.LatLng(p.latitude, p.longitude))
          .toList();

      final rawSteps = routeDetails['steps'];
      _navigationSteps = [];
      if (rawSteps is List) {
        for (final step in rawSteps) {
          if (step is Map) {
            _navigationSteps.add(
              NavigationStep.fromOSRM(Map<String, dynamic>.from(step)),
            );
          }
        }
      }

      _initializeNavigationStep();
      _setPredictedNetworkZone(start);
      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Route calculation failed.';
      notifyListeners();
    }
  }

  void _initializeNavigationStep() {
    if (_navigationSteps.isEmpty) return;
    int firstUseful = 0;
    while (firstUseful < _navigationSteps.length &&
        _navigationSteps[firstUseful].isDeparture) {
      firstUseful++;
    }
    _currentNavigationStepIndex = firstUseful < _navigationSteps.length
        ? firstUseful
        : _navigationSteps.length - 1;
    _voiceService.reset();
  }

  Future<void> updateNavigationProgress(ml.LatLng currentPosition) async {
    if (!_isNavigationActive || _routePoints.isEmpty) return;

    // 1. Off-Route Detection
    double minDistance = double.infinity;
    for (var point in _routePoints) {
      double d = _haversineDistanceMeters(currentPosition, point);
      if (d < minDistance) minDistance = d;
    }

    if (minDistance > 100.0) {
      _offRouteCount++;
      if (_offRouteCount > 3) {
        _handleOffRoute(currentPosition);
        return;
      }
    } else {
      _offRouteCount = 0;
    }

    // 2. Maneuver Progression
    if (_navigationSteps.isEmpty ||
        _currentNavigationStepIndex >= _navigationSteps.length)
      return;

    NavigationStep step = _navigationSteps[_currentNavigationStepIndex];
    double distance = _haversineDistanceMeters(
      currentPosition,
      ml.LatLng(step.latitude, step.longitude),
    );

    if (distance <= (step.isArrival ? 50.0 : 30.0)) {
      if (step.isArrival) {
        _voiceService.speakInstruction('You have arrived.');
        clearDestination();
        return;
      } else {
        _currentNavigationStepIndex++;
        if (_currentNavigationStepIndex < _navigationSteps.length) {
          step = _navigationSteps[_currentNavigationStepIndex];
          distance = _haversineDistanceMeters(
            currentPosition,
            ml.LatLng(step.latitude, step.longitude),
          );
        }
      }
    }

    _distanceToNextManeuverMeters = distance;
    if (_currentNavigationStepIndex < _navigationSteps.length) {
      await _voiceService.speakManeuver(step.instruction, distance);
    }

    // 3. Update Distance to Target
    if (_predictedNetworkZone != null) {
      _distanceToPredictedZoneKm = _haversineDistanceKm(
        currentPosition,
        _predictedNetworkZone!,
      );
    }

    notifyListeners();
  }

  Future<void> _handleOffRoute(ml.LatLng currentPosition) async {
    _voiceService.speakInstruction('Recalculating route.');
    _offRouteCount = 0;
    if (_destination != null) {
      await fetchAndPersistRoute(currentPosition, _destination!);
    }
  }

  void _setPredictedNetworkZone(ml.LatLng currentPosition) {
    if (_routePoints.length < 2) {
      _predictedNetworkZone = null;
      _distanceToPredictedZoneKm = null;
      return;
    }

    double accumulatedDistance = 0.0;
    for (int i = 1; i < _routePoints.length; i++) {
      accumulatedDistance += _haversineDistanceKm(
        _routePoints[i - 1],
        _routePoints[i],
      );
      // The dataset target generation used 2.5km as the lookahead
      if (accumulatedDistance >= 2.5) {
        _predictedNetworkZone = _routePoints[i];
        _targetBearing = _calculateBearing(
          _routePoints[i - 1],
          _routePoints[i],
        );
        _distanceToPredictedZoneKm = _haversineDistanceKm(
          currentPosition,
          _predictedNetworkZone!,
        );
        return;
      }
    }
    // Route too short
    _predictedNetworkZone = null;
  }

  double _calculateBearing(ml.LatLng p1, ml.LatLng p2) {
    final lat1 = p1.latitude * math.pi / 180;
    final lat2 = p2.latitude * math.pi / 180;
    final dLon = (p2.longitude - p1.longitude) * math.pi / 180;
    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final brng = math.atan2(y, x);
    return (brng * 180 / math.pi + 360) % 360;
  }

  double _haversineDistanceKm(ml.LatLng p1, ml.LatLng p2) {
    const r = 6371.0;
    final dLat = (p2.latitude - p1.latitude) * math.pi / 180;
    final dLon = (p2.longitude - p1.longitude) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(p1.latitude * math.pi / 180) *
            math.cos(p2.latitude * math.pi / 180) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  double _haversineDistanceMeters(ml.LatLng p1, ml.LatLng p2) {
    return _haversineDistanceKm(p1, p2) * 1000.0;
  }

  void clearDestination() {
    _destination = null;
    _routePoints = [];
    _isNavigationActive = false;
    _navigationSteps = [];
    _currentNavigationStepIndex = 0;
    _distanceToNextManeuverMeters = null;
    _predictedNetworkZone = null;
    _distanceToPredictedZoneKm = null;
    _voiceService.stop();
    notifyListeners();
  }
}
