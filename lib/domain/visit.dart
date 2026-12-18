/// Possible outcomes recorded by a field agent during a shop visit.
enum VisitOutcome {
  saleMade('Sale made'),
  followUpNeeded('Follow-up needed'),
  notInterested('Not interested'),
  shopClosed('Shop closed');

  const VisitOutcome(this.label);

  /// Human-readable label shown in the UI.
  final String label;

  static VisitOutcome fromJson(String value) {
    return VisitOutcome.values.firstWhere(
      (outcome) => outcome.name == value,
      orElse: () => throw FormatException('Unknown VisitOutcome: $value'),
    );
  }
}

/// Synchronization lifecycle state for a locally stored visit.
enum SyncStatus {
  pending('Pending'),
  syncing('Syncing'),
  synced('Synced'),
  failed('Failed, will retry');

  const SyncStatus(this.label);

  /// Human-readable badge text shown in the UI.
  final String label;

  static SyncStatus fromJson(String value) {
    return SyncStatus.values.firstWhere(
      (status) => status.name == value,
      orElse: () => throw FormatException('Unknown SyncStatus: $value'),
    );
  }
}

/// Validates a shop name for form and domain checks.
String? validateShopName(String shopName) {
  if (shopName.trim().isEmpty) {
    return 'Shop name is required.';
  }
  return null;
}

/// Validates input for creating a new visit. Returns an error message or null.
String? validateNewVisit({
  required String shopName,
  VisitOutcome? outcome,
}) {
  final shopError = validateShopName(shopName);
  if (shopError != null) {
    return shopError;
  }
  if (outcome == null) {
    return 'Outcome is required.';
  }
  return null;
}

/// Immutable domain model representing a single shop visit logged on device.
class Visit {
  Visit({
    required this.id,
    required this.shopName,
    required this.outcome,
    required this.note,
    required DateTime createdAt,
    required this.syncStatus,
    required this.attempts,
    this.lastError,
    DateTime? nextRetryAt,
  }) : createdAt = createdAt.toUtc(),
       nextRetryAt = nextRetryAt?.toUtc();

  /// Creates a validated new visit ready to be persisted locally as `pending`.
  factory Visit.createNew({
    required String id,
    required String shopName,
    required VisitOutcome outcome,
    String note = '',
    DateTime? createdAt,
  }) {
    final error = validateNewVisit(shopName: shopName, outcome: outcome);
    if (error != null) {
      throw ArgumentError.value(shopName, 'shopName', error);
    }
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Visit id must not be empty.');
    }

    return Visit(
      id: id,
      shopName: shopName.trim(),
      outcome: outcome,
      note: note.trim(),
      createdAt: (createdAt ?? DateTime.now()).toUtc(),
      syncStatus: SyncStatus.pending,
      attempts: 0,
    );
  }

  factory Visit.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final shopName = json['shopName'];
    final outcome = json['outcome'];
    final createdAtRaw = json['createdAt'];
    final syncStatus = json['syncStatus'];

    if (id is! String || id.isEmpty) {
      throw const FormatException('Invalid or missing visit id.');
    }
    if (shopName is! String || shopName.trim().isEmpty) {
      throw const FormatException('Invalid or missing shopName.');
    }
    if (outcome is! String) {
      throw const FormatException('Invalid or missing outcome.');
    }
    if (createdAtRaw is! String) {
      throw const FormatException('Invalid or missing createdAt.');
    }
    if (syncStatus is! String) {
      throw const FormatException('Invalid or missing syncStatus.');
    }

    final noteRaw = json['note'];
    final attemptsRaw = json['attempts'];
    final lastErrorRaw = json['lastError'];
    final nextRetryAtRaw = json['nextRetryAt'];

    return Visit(
      id: id,
      shopName: shopName,
      outcome: VisitOutcome.fromJson(outcome),
      note: noteRaw is String ? noteRaw : '',
      createdAt: DateTime.parse(createdAtRaw).toUtc(),
      syncStatus: SyncStatus.fromJson(syncStatus),
      attempts: attemptsRaw is int ? attemptsRaw : 0,
      lastError: lastErrorRaw is String ? lastErrorRaw : null,
      nextRetryAt: nextRetryAtRaw is String
          ? DateTime.parse(nextRetryAtRaw).toUtc()
          : null,
    );
  }

  final String id;
  final String shopName;
  final VisitOutcome outcome;
  final String note;
  final DateTime createdAt;
  final SyncStatus syncStatus;
  final int attempts;
  final String? lastError;
  final DateTime? nextRetryAt;

  /// Returns true if [createdAt] falls within [now]'s local calendar day.
  bool isToday(DateTime now) {
    final localCreated = createdAt.toLocal();
    final localNow = now.toLocal();
    return localCreated.year == localNow.year &&
        localCreated.month == localNow.month &&
        localCreated.day == localNow.day;
  }

  Visit copyWith({
    String? id,
    String? shopName,
    VisitOutcome? outcome,
    String? note,
    DateTime? createdAt,
    SyncStatus? syncStatus,
    int? attempts,
    String? lastError,
    bool clearLastError = false,
    DateTime? nextRetryAt,
    bool clearNextRetryAt = false,
  }) {
    assert(!(clearLastError && lastError != null));
    assert(!(clearNextRetryAt && nextRetryAt != null));

    return Visit(
      id: id ?? this.id,
      shopName: shopName ?? this.shopName,
      outcome: outcome ?? this.outcome,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      syncStatus: syncStatus ?? this.syncStatus,
      attempts: attempts ?? this.attempts,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      nextRetryAt: clearNextRetryAt ? null : (nextRetryAt ?? this.nextRetryAt),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'shopName': shopName,
      'outcome': outcome.name,
      'note': note,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'syncStatus': syncStatus.name,
      'attempts': attempts,
      if (lastError != null) 'lastError': lastError,
      if (nextRetryAt != null)
        'nextRetryAt': nextRetryAt!.toUtc().toIso8601String(),
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is Visit &&
        other.id == id &&
        other.shopName == shopName &&
        other.outcome == outcome &&
        other.note == note &&
        other.createdAt == createdAt &&
        other.syncStatus == syncStatus &&
        other.attempts == attempts &&
        other.lastError == lastError &&
        other.nextRetryAt == nextRetryAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    shopName,
    outcome,
    note,
    createdAt,
    syncStatus,
    attempts,
    lastError,
    nextRetryAt,
  );
}
