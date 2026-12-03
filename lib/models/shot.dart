const List<String> standardGolfClubs = [
  'Driver',
  '3W',
  'Hybrid',
  '4i',
  '5i',
  '6i',
  '7i',
  '8i',
  '9i',
  'PW',
  'GW',
  'SW',
  'LW',
  'Putter',
];

class PendingShot {
  final int holeNumber;
  final String club;
  final double startLat;
  final double startLng;
  final DateTime startedAt;

  PendingShot({
    required this.holeNumber,
    required this.club,
    required this.startLat,
    required this.startLng,
    DateTime? startedAt,
  }) : startedAt = startedAt ?? DateTime.now();
}

class Shot {
  final String? id;
  final String? roundId;
  final int holeNumber;
  final int shotNumber;
  final String? club;
  final double? startLat;
  final double? startLng;
  final double? endLat;
  final double? endLng;
  final int? distanceYards;
  final DateTime createdAt;

  Shot({
    this.id,
    this.roundId,
    required this.holeNumber,
    required this.shotNumber,
    this.club,
    this.startLat,
    this.startLng,
    this.endLat,
    this.endLng,
    this.distanceYards,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Shot copyWith({
    String? id,
    String? roundId,
    int? holeNumber,
    int? shotNumber,
    String? club,
    double? startLat,
    double? startLng,
    double? endLat,
    double? endLng,
    int? distanceYards,
    DateTime? createdAt,
  }) {
    return Shot(
      id: id ?? this.id,
      roundId: roundId ?? this.roundId,
      holeNumber: holeNumber ?? this.holeNumber,
      shotNumber: shotNumber ?? this.shotNumber,
      club: club ?? this.club,
      startLat: startLat ?? this.startLat,
      startLng: startLng ?? this.startLng,
      endLat: endLat ?? this.endLat,
      endLng: endLng ?? this.endLng,
      distanceYards: distanceYards ?? this.distanceYards,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'roundId': roundId,
      'holeNumber': holeNumber,
      'shotNumber': shotNumber,
      'club': club,
      'startLat': startLat,
      'startLng': startLng,
      'endLat': endLat,
      'endLng': endLng,
      'distanceYards': distanceYards,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory Shot.fromJson(Map<String, dynamic> json) {
    final createdAtRaw = json['createdAt'] as String?;
    return Shot(
      id: json['id'] as String?,
      roundId: json['roundId'] as String?,
      holeNumber: (json['holeNumber'] as num).toInt(),
      shotNumber: (json['shotNumber'] as num).toInt(),
      club: json['club'] as String?,
      startLat: (json['startLat'] as num?)?.toDouble(),
      startLng: (json['startLng'] as num?)?.toDouble(),
      endLat: (json['endLat'] as num?)?.toDouble(),
      endLng: (json['endLng'] as num?)?.toDouble(),
      distanceYards: (json['distanceYards'] as num?)?.toInt(),
      createdAt: createdAtRaw != null
          ? DateTime.parse(createdAtRaw)
          : DateTime.now(),
    );
  }
}
