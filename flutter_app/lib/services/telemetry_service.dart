import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/foundation.dart';
import '../models/network_measurement.dart';
import '../utils/constants.dart';

class TelemetryService {
  static const String _tableName = 'telemetry_queue';
  static const String _consentKey = 'telemetry_consent_opt_in';

  static String get _apiKey => AppConstants.telemetryApiKey;

  final String baseUrl;

  TelemetryService({String? baseUrl})
      : baseUrl = AppConstants.normalizeBaseUrl(
          baseUrl ?? AppConstants.apiBaseUrl,
        );

  Database? _db;
  final Uuid _uuid = const Uuid();
  bool _isUploading = false;

  Future<void> init() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'telemetry.db');

    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_tableName (
            idempotency_key TEXT PRIMARY KEY,
            timestamp TEXT,
            latitude REAL,
            longitude REAL,
            gps_accuracy REAL,
            speed_mps REAL,
            bearing_deg REAL,
            dbm REAL,
            rsrp REAL,
            rsrq REAL,
            sinr REAL,
            network_type TEXT,
            level INTEGER,
            target_latitude REAL,
            target_longitude REAL,
            target_distance_km REAL,
            target_bearing_deg REAL,
            trip_id TEXT
          )
        ''');
      },
    );
  }

  Future<bool> hasConsent() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_consentKey) ?? false;
  }

  Future<void> setConsent(bool consented) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_consentKey, consented);
    if (!consented) {
      await clearQueue(); // purge data if they revoke consent
    }
  }

  Future<void> enqueueMeasurement({
    required NetworkMeasurement measurement,
    required String tripId,
    double? gpsAccuracy,
    double? speedMps,
    double? bearingDeg,
    double? rsrp,
    double? rsrq,
    double? sinr,
    double? targetLatitude,
    double? targetLongitude,
    double? targetDistanceKm,
    double? targetBearingDeg,
  }) async {
    if (!await hasConsent()) return;
    if (_db == null) await init();

    final record = {
      'idempotency_key': _uuid.v4(),
      'timestamp': measurement.timestamp.toIso8601String(),
      'latitude': measurement.latitude,
      'longitude': measurement.longitude,
      'gps_accuracy': gpsAccuracy,
      'speed_mps': speedMps,
      'bearing_deg': bearingDeg,
      'dbm': measurement.dbm,
      'rsrp': rsrp,
      'rsrq': rsrq,
      'sinr': sinr,
      'network_type': measurement.networkType,
      'level': measurement.level,
      'target_latitude': targetLatitude,
      'target_longitude': targetLongitude,
      'target_distance_km': targetDistanceKm,
      'target_bearing_deg': targetBearingDeg,
      'trip_id': tripId,
    };

    await _db!.insert(
      _tableName,
      record,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> flushQueue() async {
    if (_db == null) await init();
    if (_isUploading) return;

    final countSq = Sqflite.firstIntValue(
      await _db!.rawQuery('SELECT COUNT(*) FROM $_tableName'),
    );
    if (countSq == null || countSq == 0) return;

    _isUploading = true;
    try {
      final records = await _db!.query(_tableName, limit: 100);
      if (records.isEmpty) return;

      final url = Uri.parse('$baseUrl/telemetry');

      if (_apiKey.isEmpty) {
        debugPrint(
          'WARNING: Telemetry upload skipped because TELEMETRY_API_KEY is not configured. '
          'Use --dart-define-from-file=env.json to specify TELEMETRY_API_KEY.',
        );
        return;
      }

      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'X-API-Key': _apiKey,
            },
            body: json.encode({'records': records}),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final List<String> ids =
            records.map((e) => e['idempotency_key'] as String).toList();
        await _db!.delete(
          _tableName,
          where:
              'idempotency_key IN (${List.filled(ids.length, '?').join(',')})',
          whereArgs: ids,
        );
        debugPrint('Successfully uploaded ${ids.length} telemetry records.');
      } else {
        debugPrint(
          'Failed to upload telemetry: ${response.statusCode} ${response.body}',
        );
      }
    } catch (e) {
      debugPrint('Exception flushing telemetry queue: $e');
    } finally {
      _isUploading = false;
    }
  }

  Future<void> clearQueue() async {
    if (_db != null) {
      await _db!.delete(_tableName);
    }
  }

  Future<List<JsonMap>> getHistory() async {
    if (_db == null) await init();
    return await _db!.query(_tableName, limit: 100, orderBy: 'timestamp DESC');
  }
}