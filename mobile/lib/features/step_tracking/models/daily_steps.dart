enum StepSyncStatus { pending, syncing, synced, failed }

class DailySteps {
  const DailySteps({required this.userId, required this.date,
    required this.count, required this.updatedAt, required this.source,
    this.createdAt, this.syncedAt, this.syncedStepCount,
    this.syncStatus = StepSyncStatus.pending, this.devSteps = 0,
    this.legacyStepCount});

  final int userId;
  final String date;
  final int count;
  final int devSteps;
  /// Frozen pre-migration count carried by the existing database row.
  /// Null means the value was not supplied by an in-memory/test repository.
  final int? legacyStepCount;
  int get realCount => count - devSteps;
  final DateTime updatedAt;
  final String source;
  final DateTime? createdAt;
  final DateTime? syncedAt;
  final int? syncedStepCount;
  final StepSyncStatus syncStatus;

  static String dateKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  Map<String, Object?> toMap() => {
    'user_id': userId, 'step_date': date, 'step_count': count,
    if (devSteps != 0) 'dev_steps': devSteps,
    'updated_at': updatedAt.toUtc().toIso8601String(), 'source': source,
    'created_at': (createdAt ?? updatedAt).toUtc().toIso8601String(),
    'synced_at': syncedAt?.toUtc().toIso8601String(),
    'synced_step_count': syncedStepCount,
    'sync_status': syncStatus.name.toUpperCase(),
  };

  factory DailySteps.fromMap(Map<String, Object?> row) => DailySteps(
    userId: row['user_id'] as int, date: row['step_date'] as String,
    count: row['step_count'] as int,
    devSteps: row['dev_steps'] as int? ?? 0,
    legacyStepCount: row['legacy_step_count'] as int?,
    updatedAt: DateTime.parse(row['updated_at'] as String),
    source: row['source'] as String,
    createdAt: DateTime.parse(row['created_at'] as String),
    syncedAt: row['synced_at'] == null ? null : DateTime.parse(row['synced_at'] as String),
    syncedStepCount: row['synced_step_count'] as int?,
    syncStatus: StepSyncStatus.values.byName((row['sync_status'] as String).toLowerCase()),
  );
}
