class NetworkMeasurement {
  final double latitude;
  final double longitude;
  final double dbm;
  final int level;
  final String networkType;
  final DateTime timestamp;

  NetworkMeasurement({
    required this.latitude,
    required this.longitude,
    required this.dbm,
    required this.level,
    required this.networkType,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() {
    return {
      'latitude': latitude,
      'longitude': longitude,
      'dbm': dbm,
      'level': level,
      'network_type': networkType,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  factory NetworkMeasurement.fromJson(Map<String, dynamic> json) {
    return NetworkMeasurement(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      dbm: (json['dbm'] as num).toDouble(),
      level: (json['level'] as num).toInt(),
      networkType: json['network_type']?.toString() ?? 'Unknown',
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }
}
