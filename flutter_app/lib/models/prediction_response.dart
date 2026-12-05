class PredictionResponse {
  final bool predictionAvailable;
  final int predictedLevel;
  final String status;
  final List<double> probabilities;
  final double confidence;
  final String predictionHorizon;
  final double targetLatitude;
  final double targetLongitude;
  final DateTime timestamp;
  final String errorMessage;

  PredictionResponse({
    required this.predictionAvailable,
    required this.predictedLevel,
    required this.status,
    required this.probabilities,
    required this.confidence,
    required this.predictionHorizon,
    required this.targetLatitude,
    required this.targetLongitude,
    required this.timestamp,
    required this.errorMessage,
  });

  bool get isCriticalNetwork => predictionAvailable && predictedLevel == 0;

  bool get isWeakNetwork => predictionAvailable && predictedLevel == 1;

  bool get isLowNetwork => isCriticalNetwork || isWeakNetwork;

  double get effectiveConfidence {
    if (!predictionAvailable) return 0.0;
    if (predictedLevel >= 0 && predictedLevel < probabilities.length) {
      return probabilities[predictedLevel].clamp(0.0, 1.0).toDouble();
    }
    return confidence.clamp(0.0, 1.0).toDouble();
  }

  factory PredictionResponse.fromJson(Map<String, dynamic> json) {
    final rawTimestamp = json['timestamp'];
    final parsedTimestamp = rawTimestamp != null
        ? (DateTime.tryParse(rawTimestamp.toString()) ?? DateTime.now())
        : DateTime.now();

    return PredictionResponse(
      predictionAvailable: json['prediction_available'] == true,
      predictedLevel: (json['predicted_level'] as num?)?.toInt() ?? -1,
      status: json['status']?.toString() ?? 'Unknown',
      probabilities:
          (json['probabilities'] as List<dynamic>?)
              ?.whereType<num>()
              .map((e) => e.toDouble())
              .toList() ??
          const [],
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      predictionHorizon: json['prediction_horizon']?.toString() ?? '2-5 km',
      targetLatitude: (json['target_latitude'] as num?)?.toDouble() ?? 0.0,
      targetLongitude: (json['target_longitude'] as num?)?.toDouble() ?? 0.0,
      timestamp: parsedTimestamp,
      errorMessage: json['error_message']?.toString() ?? '',
    );
  }
}