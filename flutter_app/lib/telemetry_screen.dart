import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

class TelemetryScreen extends StatefulWidget {
  const TelemetryScreen({Key? key}) : super(key: key);

  @override
  State<TelemetryScreen> createState() => _TelemetryScreenState();
}

class _TelemetryScreenState extends State<TelemetryScreen> {
  static const MethodChannel _networkChannel = MethodChannel(
    'com.neteyeai.neteye_ai/network',
  );

  Timer? _timer;
  bool _isCollecting = false;
  int _samplesCollected = 0;
  DateTime? _collectionStartTime;

  // Storage for CSV
  List<String> _csvRows = [];

  // Current values
  String _networkType = 'Unknown';
  int? _cellId;
  int? _pci;
  int? _arfcn;
  int? _rsrp;
  int? _rsrq;
  int? _sinr;
  String? _error;

  double? _latitude;
  double? _longitude;
  double? _accuracy;
  double? _speed;
  double? _bearing;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetchData() async {
    try {
      // 1. Get Location
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 5),
        );
      } catch (e) {
        // Fall back to last known
        position = await Geolocator.getLastKnownPosition();
      }

      // 2. Get Cellular Telemetry
      final Map<dynamic, dynamic>? telemetryData = await _networkChannel
          .invokeMethod('getRawTelemetry');

      if (mounted) {
        setState(() {
          if (telemetryData != null) {
            _error = telemetryData['error'] as String?;
            _networkType =
                telemetryData['network_type'] as String? ?? 'Unknown';
            _cellId = (telemetryData['cell_id'] as num?)?.toInt();
            _pci = (telemetryData['pci'] as num?)?.toInt();
            _arfcn = (telemetryData['arfcn'] as num?)?.toInt();
            _rsrp = (telemetryData['rsrp'] as num?)?.toInt();
            _rsrq = (telemetryData['rsrq'] as num?)?.toInt();
            _sinr = (telemetryData['sinr'] as num?)?.toInt();
          }

          if (position != null) {
            _latitude = position.latitude;
            _longitude = position.longitude;
            _accuracy = position.accuracy;
            _speed = position.speed;
            _bearing = position.heading;
          }

          if (_isCollecting) {
            _recordSample();
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
        });
      }
    }
  }

  void _recordSample() {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final row = [
      timestamp.toString(),
      _latitude?.toString() ?? '',
      _longitude?.toString() ?? '',
      _accuracy?.toString() ?? '',
      _speed?.toString() ?? '',
      _bearing?.toString() ?? '',
      _networkType,
      _cellId?.toString() ?? '',
      _pci?.toString() ?? '',
      _arfcn?.toString() ?? '',
      _rsrp?.toString() ?? '',
      _rsrq?.toString() ?? '',
      _sinr?.toString() ?? '',
    ].join(',');

    _csvRows.add(row);
    _samplesCollected++;
  }

  Future<void> _startCollection() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        setState(() { _error = "Location services disabled."; });
      }
      return;
    }
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) {
          setState(() { _error = "Location permissions denied."; });
        }
        return;
      }
    }
    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        setState(() { _error = "Location permissions permanently denied."; });
      }
      return;
    }

    await Permission.phone.request();

    setState(() {
      _isCollecting = true;
      _samplesCollected = 0;
      _collectionStartTime = DateTime.now();
      _csvRows = [
        'timestamp,latitude,longitude,gps_accuracy,speed,bearing,network_type,cell_id,pci,arfcn,rsrp,rsrq,sinr',
      ];
    });

    // Initial fetch, then periodic
    _fetchData();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _fetchData();
    });
  }

  void _stopCollection() {
    _timer?.cancel();
    setState(() {
      _isCollecting = false;
    });
  }

  Future<void> _exportCsv() async {
    if (_csvRows.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('No data to export')));
      return;
    }

    try {
      final directory = await getExternalStorageDirectory();
      if (directory == null) {
        throw Exception("Cannot access external storage");
      }

      final fileName = 'telemetry_${DateTime.now().millisecondsSinceEpoch}.csv';
      final file = File('${directory.path}/$fileName');

      await file.writeAsString(_csvRows.join('\n'));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to: ${file.path}'),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    }
  }

  String _formatDuration(DateTime? start) {
    if (start == null) return "00:00";
    final diff = DateTime.now().difference(start);
    final minutes = diff.inMinutes.toString().padLeft(2, '0');
    final seconds = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return "$minutes:$seconds";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Diagnostic Telemetry (Test)'),
        backgroundColor: Colors.blueGrey,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Controls
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton(
                  onPressed: _isCollecting ? null : _startCollection,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                  ),
                  child: const Text('START COLLECTION'),
                ),
                ElevatedButton(
                  onPressed: _isCollecting ? _stopCollection : null,
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                  child: const Text('STOP COLLECTION'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Center(
              child: ElevatedButton(
                onPressed: !_isCollecting && _csvRows.isNotEmpty
                    ? _exportCsv
                    : null,
                child: const Text('EXPORT CSV'),
              ),
            ),
            const SizedBox(height: 24),

            // Collection Status
            Container(
              padding: const EdgeInsets.all(12),
              color: Colors.grey.shade200,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Status: ${_isCollecting ? "RECORDING" : "STOPPED"}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _isCollecting ? Colors.red : Colors.black,
                    ),
                  ),
                  Text('Samples collected: $_samplesCollected'),
                  Text('Duration: ${_formatDuration(_collectionStartTime)}'),
                  if (_error != null)
                    Text(
                      'Error: $_error',
                      style: const TextStyle(color: Colors.red),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Cellular Data
            const Text(
              'CELLULAR',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Divider(),
            _buildRow('NETWORK TYPE', _networkType),
            _buildRow('CELL ID', _cellId?.toString()),
            _buildRow('PCI', _pci?.toString()),
            _buildRow('ARFCN', _arfcn?.toString()),
            _buildRow('RSRP', _rsrp != null ? '$_rsrp dBm' : null),
            _buildRow('RSRQ', _rsrq != null ? '$_rsrq dB' : null),
            _buildRow('SINR', _sinr != null ? '$_sinr dB' : null),
            const SizedBox(height: 24),

            // GPS Data
            const Text(
              'GPS',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Divider(),
            _buildRow('LATITUDE', _latitude?.toStringAsFixed(6)),
            _buildRow('LONGITUDE', _longitude?.toStringAsFixed(6)),
            _buildRow(
              'ACCURACY',
              _accuracy != null ? '${_accuracy!.toStringAsFixed(1)} m' : null,
            ),
            _buildRow(
              'SPEED',
              _speed != null ? '${_speed!.toStringAsFixed(1)} m/s' : null,
            ),
            _buildRow(
              'BEARING',
              _bearing != null ? '${_bearing!.toStringAsFixed(1)}°' : null,
            ),
            _buildRow(
              'TIMESTAMP',
              DateTime.now().toIso8601String().split('.')[0],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(String label, String? value) {
    final bool isAvailable =
        value != null && value.isNotEmpty && value != 'null';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          Row(
            children: [
              Text(
                isAvailable ? value : 'NULL',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  color: isAvailable ? Colors.black87 : Colors.red,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                isAvailable ? Icons.check_circle : Icons.cancel,
                color: isAvailable ? Colors.green : Colors.red,
                size: 16,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
