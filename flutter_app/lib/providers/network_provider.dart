import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;
import 'package:uuid/uuid.dart';
import '../models/network_measurement.dart';
import '../models/prediction_response.dart';
import '../models/workflow_state.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/network_service.dart';
import '../services/telemetry_service.dart';
import 'navigation_provider.dart';

class NetworkProvider with ChangeNotifier {
  final LocationService _locationService = LocationService();
  final ApiService _apiService = ApiService();
  final NetworkService _networkService = NetworkService();
  final TelemetryService _telemetryService = TelemetryService();
  TelemetryService get telemetryService => _telemetryService;

  final List<NetworkMeasurement> _measurements = [];
  Position? _currentPosition;
  PredictionResponse? _latestPrediction;
  double _currentDbm = -999.0;
  String _networkType = "Unavailable";
  bool _isTracking = false;
  bool _isBackendHealthy = false;
  bool _isInternetConnected = false;
  bool _userOptedOffline = false;
  String _statusMessage = "Idle";
  AppWorkflowState _workflowState = AppWorkflowState.online;
  NavigationProvider? _navigationProvider;
  StreamSubscription<Position>? _positionSubscription;
  Timer? _telemetryFlushTimer;
  Timer? _connectivityTimer;

  // Callbacks for UI
  void Function()? onConnectionRestored;

  bool _telemetryConsent = false;
  String _tripId = "unknown";
  bool _disposed = false;

  NetworkProvider() {
    _initTelemetry();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  Future<void> _initTelemetry() async {
    await _telemetryService.init();
    _telemetryConsent = await _telemetryService.hasConsent();
    notifyListeners();
  }

  bool get hasTelemetryConsent => _telemetryConsent;
  bool get isInternetConnected => _isInternetConnected;
  bool get isBackendHealthy => _isBackendHealthy;
  bool get userOptedOffline => _userOptedOffline;

  Future<void> setTelemetryConsent(bool consented) async {
    await _telemetryService.setConsent(consented);
    _telemetryConsent = consented;
    notifyListeners();
  }

  void switchToOfflineMode() {
    if (_userOptedOffline) return;
    _userOptedOffline = true;
    _workflowState = AppWorkflowState.offlineNavigation;
    _latestPrediction = null;
    notifyListeners();
  }

  List<NetworkMeasurement> get measurements =>
      UnmodifiableListView(_measurements);
  Position? get currentPosition => _currentPosition;
  PredictionResponse? get latestPrediction => _latestPrediction;
  double get currentDbm => _currentDbm;
  String get networkType => _networkType;
  bool get isTracking => _isTracking;
  String get statusMessage => _statusMessage;
  AppWorkflowState get workflowState => _workflowState;

  bool get _hasActiveRoute {
    final nav = _navigationProvider;
    if (nav == null) return false;
    if (!nav.isNavigationActive) return false;
    if (nav.routePoints.length < 2) return false;
    return true;
  }

  void updateNavigationProvider(NavigationProvider nav) {
    final navChanged = _navigationProvider != nav;
    _navigationProvider = nav;
    final stateChanged = _resetPredictionIfNoRoute();
    if (navChanged || stateChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    }
  }

  bool _resetPredictionIfNoRoute() {
    if (_hasActiveRoute) return false;
    bool changed = false;
    if (_latestPrediction != null) {
      _latestPrediction = null;
      changed = true;
    }
    if (_userOptedOffline) {
      _userOptedOffline = false;
      changed = true;
    }
    if (_workflowState != AppWorkflowState.online) {
      _workflowState = AppWorkflowState.online;
      changed = true;
    }
    if (changed) {
      debugPrint('NETWORK_DIAG: No active route. Prediction reset.');
    }
    return changed;
  }

  Future<void> _checkConnectivity() async {
    final previousInternet = _isInternetConnected;
    final previousBackend = _isBackendHealthy;

    bool internetOk = false;
    bool backendOk = false;

    // Verify real internet access using an HTTPS request.
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);

    try {
      final request = await client
          .getUrl(Uri.parse('https://www.google.com/generate_204'))
          .timeout(const Duration(seconds: 5));

      final response = await request.close()
          .timeout(const Duration(seconds: 5));

      internetOk = response.statusCode == 204;
      await response.drain<void>();
    } catch (e) {
      debugPrint('NETWORK_DIAG: Internet check failed: $e');
      internetOk = false;
    } finally {
      client.close(force: true);
    }

    // Check backend health independently of the internet result.
    try {
      backendOk = await _apiService.checkHealth()
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('NETWORK_DIAG: Backend check failed: $e');
      backendOk = false;
    }

    _isInternetConnected = internetOk;
    _isBackendHealthy = backendOk;

    // Never retain a prediction after connectivity is lost.
    if (!internetOk || !backendOk) {
      _latestPrediction = null;
    }

    if (_userOptedOffline && internetOk && backendOk) {
      _userOptedOffline = false;
      _workflowState = AppWorkflowState.online;
      onConnectionRestored?.call();
    }

    if (previousInternet != internetOk ||
        previousBackend != backendOk) {
      debugPrint(
        'NETWORK_DIAG: Internet=$internetOk, Backend=$backendOk',
      );
      notifyListeners();
    }
  }

  Future<void> startTracking() async {
    if (_isTracking) return;
    await _checkConnectivity();
    _isBackendHealthy = await _apiService.checkHealth();
    await [Permission.location, Permission.phone].request();
    if (!await _locationService.checkPermissions()) return;

    _tripId = const Uuid().v4();
    _isTracking = true;
    _userOptedOffline = false;
    _workflowState = AppWorkflowState.online;

    try {
      final initialPos = await _locationService.getCurrentLocation();
      if (initialPos != null) {
        _onLocationUpdate(initialPos);
      }
    } catch (_) {}

    _positionSubscription = _locationService.getLocationStream().listen(
      _onLocationUpdate,
      onError: (e) => stopTracking(),
    );

    _telemetryFlushTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_isBackendHealthy && _isInternetConnected) {
        _telemetryService.flushQueue();
      }
    });

    _connectivityTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _checkConnectivity();
    });

    notifyListeners();
  }

  void stopTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _telemetryFlushTimer?.cancel();
    _telemetryFlushTimer = null;
    _connectivityTimer?.cancel();
    _connectivityTimer = null;
    _isTracking = false;
    notifyListeners();
  }

  Future<void> _onLocationUpdate(Position position) async {
    _currentPosition = position;
    _resetPredictionIfNoRoute();

    // Check navigation off-route
    _navigationProvider?.updateNavigationProgress(
      ml.LatLng(position.latitude, position.longitude),
    );

    final signalData = await _networkService.getSignalData();
    final rawData = await _networkService.getRawTelemetry();
    _networkType = await _networkService.getNetworkType();

    final dbm = (signalData?['dbm'] as num?)?.toDouble() ?? -999.0;
    final level = (signalData?['level'] as int?) ?? 0;
    _currentDbm = dbm;

    final measurement = NetworkMeasurement(
      latitude: position.latitude,
      longitude: position.longitude,
      dbm: dbm,
      level: level,
      networkType: _networkType,
      timestamp: DateTime.now(),
    );

    _addMeasurement(measurement);

    if (_telemetryConsent) {
      final nav = _navigationProvider;
      _telemetryService.enqueueMeasurement(
        measurement: measurement,
        tripId: _tripId,
        gpsAccuracy: position.accuracy,
        speedMps: position.speed,
        bearingDeg: position.heading,
        rsrp: (rawData?['rsrp'] as num?)?.toDouble(),
        rsrq: (rawData?['rsrq'] as num?)?.toDouble(),
        sinr: (rawData?['sinr'] as num?)?.toDouble(),
        targetLatitude: nav?.predictedNetworkZone?.latitude,
        targetLongitude: nav?.predictedNetworkZone?.longitude,
        targetDistanceKm: nav?.distanceToPredictedZoneKm,
        targetBearingDeg: nav?.targetBearing,
      );
    }
    notifyListeners();
  }

  void _addMeasurement(NetworkMeasurement m) {
    if (_measurements.length >= 10) _measurements.removeAt(0);
    _measurements.add(m);

    if (_measurements.length == 10 && _hasActiveRoute) {
      _fetchPrediction();
    }
  }

  Future<void> _fetchPrediction() async {
    final nav = _navigationProvider;
    if (nav == null || !_hasActiveRoute) return;

    final target = nav.predictedNetworkZone;
    if (target == null) {
      if (_workflowState != AppWorkflowState.routeTooShort && !_userOptedOffline) {
        _workflowState = AppWorkflowState.routeTooShort;
        _latestPrediction = null;
        notifyListeners();
      }
      return;
    }

    if (_userOptedOffline || !_isInternetConnected || !_isBackendHealthy) {
      return;
    }

    try {
      final prediction = await _apiService.getPrediction(
        sequence: _measurements,
        targetLat: target.latitude,
        targetLng: target.longitude,
        targetDistanceKm: nav.distanceToPredictedZoneKm ?? 2.5,
        targetBearing: nav.targetBearing,
      );

      if (!_hasActiveRoute) return; // cancelled while fetching

      _latestPrediction = prediction;

      if (prediction == null || !prediction.predictionAvailable) {
        if (!_userOptedOffline) {
          _workflowState = AppWorkflowState.predictionUnavailable;
        }
      } else {
        if (prediction.predictedLevel == 0 && !_userOptedOffline) {
          _workflowState = AppWorkflowState.lowNetworkPredicted;
        } else if (!_userOptedOffline) {
          _workflowState = AppWorkflowState.online;
        }
      }
    } catch (e) {
      if (!_userOptedOffline) {
        _workflowState = AppWorkflowState.predictionUnavailable;
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _positionSubscription?.cancel();
    _telemetryFlushTimer?.cancel();
    _connectivityTimer?.cancel();
    super.dispose();
  }
}
