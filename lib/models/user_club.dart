enum ClubCategory {
  wood,
  hybrid,
  iron,
  wedge,
  putter;

  String get displayLabel {
    return switch (this) {
      ClubCategory.wood => 'Woods',
      ClubCategory.hybrid => 'Hybrids',
      ClubCategory.iron => 'Irons',
      ClubCategory.wedge => 'Wedges',
      ClubCategory.putter => 'Putter',
    };
  }

  int get displayOrder => index;

  int get defaultCustomSortOrder {
    return switch (this) {
      ClubCategory.wood => 45,
      ClubCategory.hybrid => 75,
      ClubCategory.iron => 145,
      ClubCategory.wedge => 185,
      ClubCategory.putter => 195,
    };
  }
}

class ClubPreset {
  final String name;
  final ClubCategory category;
  final int sortOrder;

  const ClubPreset({
    required this.name,
    required this.category,
    required this.sortOrder,
  });
}

const List<ClubPreset> presetGolfClubs = [
  ClubPreset(name: 'Driver', category: ClubCategory.wood, sortOrder: 10),
  ClubPreset(name: '3W', category: ClubCategory.wood, sortOrder: 20),
  ClubPreset(name: '5W', category: ClubCategory.wood, sortOrder: 30),
  ClubPreset(name: '7W', category: ClubCategory.wood, sortOrder: 40),
  ClubPreset(name: '3H', category: ClubCategory.hybrid, sortOrder: 50),
  ClubPreset(name: '4H', category: ClubCategory.hybrid, sortOrder: 60),
  ClubPreset(name: '5H', category: ClubCategory.hybrid, sortOrder: 70),
  ClubPreset(name: '3i', category: ClubCategory.iron, sortOrder: 80),
  ClubPreset(name: '4i', category: ClubCategory.iron, sortOrder: 90),
  ClubPreset(name: '5i', category: ClubCategory.iron, sortOrder: 100),
  ClubPreset(name: '6i', category: ClubCategory.iron, sortOrder: 110),
  ClubPreset(name: '7i', category: ClubCategory.iron, sortOrder: 120),
  ClubPreset(name: '8i', category: ClubCategory.iron, sortOrder: 130),
  ClubPreset(name: '9i', category: ClubCategory.iron, sortOrder: 140),
  ClubPreset(name: 'PW', category: ClubCategory.wedge, sortOrder: 150),
  ClubPreset(name: 'GW', category: ClubCategory.wedge, sortOrder: 160),
  ClubPreset(name: 'SW', category: ClubCategory.wedge, sortOrder: 170),
  ClubPreset(name: 'LW', category: ClubCategory.wedge, sortOrder: 180),
  ClubPreset(name: 'Putter', category: ClubCategory.putter, sortOrder: 190),
];

class UserClub {
  final String? id;
  final String? userId;
  final String name;
  final ClubCategory category;
  final int sortOrder;
  final int? targetYardage;
  final DateTime createdAt;

  UserClub({
    this.id,
    this.userId,
    required this.name,
    required this.category,
    this.sortOrder = 0,
    this.targetYardage,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  UserClub copyWith({
    String? id,
    String? userId,
    String? name,
    ClubCategory? category,
    int? sortOrder,
    int? targetYardage,
    bool clearTargetYardage = false,
    DateTime? createdAt,
  }) {
    return UserClub(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      category: category ?? this.category,
      sortOrder: sortOrder ?? this.sortOrder,
      targetYardage: clearTargetYardage
          ? null
          : (targetYardage ?? this.targetYardage),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'id': id,
      if (userId != null) 'user_id': userId,
      'name': name,
      'category': category.name,
      'sort_order': sortOrder,
      'target_yardage': targetYardage,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory UserClub.fromJson(Map<String, dynamic> json) {
    final rawSortOrder = json['sort_order'] ?? json['sortOrder'];
    final rawTargetYardage = json['target_yardage'] ?? json['targetYardage'];
    final rawCreatedAt = (json['created_at'] ?? json['createdAt']) as String?;

    return UserClub(
      id: json['id'] as String?,
      userId: (json['user_id'] ?? json['userId']) as String?,
      name: json['name'] as String,
      category: ClubCategory.values.byName(
        (json['category'] as String).trim().toLowerCase(),
      ),
      sortOrder: rawSortOrder is num ? rawSortOrder.toInt() : 0,
      targetYardage: rawTargetYardage is num ? rawTargetYardage.toInt() : null,
      createdAt: rawCreatedAt != null
          ? DateTime.parse(rawCreatedAt)
          : DateTime.now(),
    );
  }
}
