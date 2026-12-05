class NavigationStep {
  final String instruction;
  final String maneuverType;
  final String modifier;
  final String roadName;

  final double distanceMeters;
  final double durationSeconds;

  final double latitude;
  final double longitude;

  NavigationStep({
    required this.instruction,
    required this.maneuverType,
    required this.modifier,
    required this.roadName,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.latitude,
    required this.longitude,
  });

  factory NavigationStep.fromOSRM(Map<String, dynamic> json) {
    final maneuver = json['maneuver'] is Map
        ? Map<String, dynamic>.from(json['maneuver'])
        : <String, dynamic>{};

    final location = maneuver['location'] is List
        ? maneuver['location'] as List
        : <dynamic>[];

    final double longitude = location.isNotEmpty && location[0] is num
        ? (location[0] as num).toDouble()
        : 0.0;

    final double latitude = location.length >= 2 && location[1] is num
        ? (location[1] as num).toDouble()
        : 0.0;

    final String type = maneuver['type']?.toString() ?? 'unknown';

    final String modifier = maneuver['modifier']?.toString() ?? '';

    final String name = json['name']?.toString() ?? '';

    final double distance = json['distance'] is num
        ? (json['distance'] as num).toDouble()
        : 0.0;

    final double duration = json['duration'] is num
        ? (json['duration'] as num).toDouble()
        : 0.0;

    return NavigationStep(
      instruction: _buildInstruction(
        type: type,
        modifier: modifier,
        roadName: name,
      ),
      maneuverType: type,
      modifier: modifier,
      roadName: name,
      distanceMeters: distance,
      durationSeconds: duration,
      latitude: latitude,
      longitude: longitude,
    );
  }

  static String _buildInstruction({
    required String type,
    required String modifier,
    required String roadName,
  }) {
    String instruction;

    switch (type) {
      case 'depart':
        instruction = 'Start navigation';
        break;

      case 'arrive':
        instruction = 'You have arrived';
        break;

      case 'turn':
        instruction = _turnInstruction(modifier);
        break;

      case 'new name':
        instruction = 'Continue';
        break;

      case 'merge':
        instruction = 'Merge';
        break;

      case 'on ramp':
        instruction = 'Take the ramp';
        break;

      case 'off ramp':
        instruction = 'Take the exit ramp';
        break;

      case 'fork':
        instruction = _forkInstruction(modifier);
        break;

      case 'roundabout':
      case 'rotary':
        instruction = 'Enter the roundabout';
        break;

      case 'continue':
        instruction = 'Continue straight';
        break;

      case 'notification':
        instruction = 'Continue';
        break;

      default:
        instruction = 'Continue';
    }

    if (roadName.isNotEmpty && type != 'arrive' && type != 'depart') {
      return '$instruction onto $roadName';
    }

    return instruction;
  }

  static String _turnInstruction(String modifier) {
    switch (modifier) {
      case 'left':
        return 'Turn left';

      case 'right':
        return 'Turn right';

      case 'slight left':
        return 'Keep slightly left';

      case 'slight right':
        return 'Keep slightly right';

      case 'sharp left':
        return 'Turn sharply left';

      case 'sharp right':
        return 'Turn sharply right';

      case 'uturn':
        return 'Make a U-turn';

      default:
        return 'Turn';
    }
  }

  static String _forkInstruction(String modifier) {
    switch (modifier) {
      case 'left':
        return 'Keep left at the fork';

      case 'right':
        return 'Keep right at the fork';

      default:
        return 'Continue at the fork';
    }
  }

  bool get isArrival => maneuverType == 'arrive';

  bool get isDeparture => maneuverType == 'depart';

  bool get isTurn => maneuverType == 'turn';

  bool get isRoundabout =>
      maneuverType == 'roundabout' || maneuverType == 'rotary';
}
