class Municipality {
  const Municipality({
    this.id,
    required this.name,
    required this.geoJsonFileName,
    this.geoJsonPath,
    this.geoJsonContent,
    this.parcelCount = 0,
    this.isDeleted = false,
    this.syncStatus = 'pending',
    this.remoteId,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String? id;
  final String name;
  final String geoJsonFileName;
  final String? geoJsonPath;
  final String? geoJsonContent;
  final int parcelCount;
  final bool isDeleted;
  final String syncStatus;
  final String? remoteId;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  Municipality copyWith({
    String? id,
    String? name,
    String? geoJsonFileName,
    String? geoJsonPath,
    String? geoJsonContent,
    int? parcelCount,
    bool? isDeleted,
    String? syncStatus,
    String? remoteId,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    return Municipality(
      id: id ?? this.id,
      name: name ?? this.name,
      geoJsonFileName: geoJsonFileName ?? this.geoJsonFileName,
      geoJsonPath: geoJsonPath ?? this.geoJsonPath,
      geoJsonContent: geoJsonContent ?? this.geoJsonContent,
      parcelCount: parcelCount ?? this.parcelCount,
      isDeleted: isDeleted ?? this.isDeleted,
      syncStatus: syncStatus ?? this.syncStatus,
      remoteId: remoteId ?? this.remoteId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  factory Municipality.fromJson(Map<String, Object?> json) {
    return Municipality(
      id: json['id'] as String?,
      name: json['name'] as String,
      geoJsonFileName: json['geoJsonFileName'] as String,
      geoJsonPath: json['geoJsonPath'] as String?,
      geoJsonContent: json['geoJsonContent'] as String?,
      parcelCount: json['parcelCount'] as int? ?? 0,
      isDeleted: json['isDeleted'] as bool? ?? false,
      syncStatus: json['syncStatus'] as String? ?? 'pending',
      remoteId: json['remoteId'] as String?,
      createdAt: _dateTimeFromJson(json['createdAt']),
      updatedAt: _dateTimeFromJson(json['updatedAt']),
      deletedAt: _dateTimeFromJson(json['deletedAt']),
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'name': name,
      'geoJsonFileName': geoJsonFileName,
      'geoJsonPath': geoJsonPath,
      'geoJsonContent': geoJsonContent,
      'parcelCount': parcelCount,
      'isDeleted': isDeleted,
      'syncStatus': syncStatus,
      'remoteId': remoteId,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'deletedAt': deletedAt?.toIso8601String(),
    };
  }
}

DateTime? _dateTimeFromJson(Object? value) {
  if (value is String) {
    return DateTime.tryParse(value);
  }

  return null;
}
