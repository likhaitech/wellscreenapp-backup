/// The guardian's Synchronization Report, built from the sync log the
/// child's phone keeps (`syncLog`, one entry per sync attempt, written by
/// ChildHomeScreen._recordSyncOutcome) and the time the child profile was
/// last updated. Pure, so it is unit tested.
///
/// Outcomes in the log:
/// * `synced` - the usage data reached the server;
/// * `queued_offline` - the phone was offline, so the data was saved on
///   the phone (an offline record) and sent later;
/// * `failed_timeout` / `failed_exception` - a failed attempt; the data
///   stays saved on the phone and is retried.
enum SyncHealth {
  /// Synced within [SyncReport.upToDateWindow].
  upToDate,

  /// Last successful sync is older than that.
  delayed,

  /// Nothing synced yet.
  never,
}

class SyncReport {
  const SyncReport({
    required this.attempts,
    required this.successful,
    required this.offlineRecords,
    required this.failed,
    required this.recoveredAfterOffline,
    required this.lastSuccess,
    required this.lastFailure,
    required this.averageRecovery,
    required this.health,
    required this.lastUpdated,
  });

  /// The child's phone syncs about every 5 minutes while WellScreen is
  /// open, so 15 minutes leaves room for two missed rounds.
  static const Duration upToDateWindow = Duration(minutes: 15);

  final int attempts;
  final int successful;

  /// Attempts made while offline: the data was saved on the phone.
  final int offlineRecords;

  /// Timeouts and errors.
  final int failed;

  /// Successful syncs that delivered data saved while offline.
  final int recoveredAfterOffline;
  final DateTime? lastSuccess;
  final DateTime? lastFailure;

  /// Average time from saving offline to reaching the server.
  final Duration? averageRecovery;
  final SyncHealth health;

  /// When the guardian last received data from the child's phone.
  final DateTime? lastUpdated;

  static bool isFailure(Object? outcome) =>
      outcome is String && outcome.startsWith('failed');

  static DateTime? _time(Map<String, dynamic> entry) {
    final ms = entry['timestampMs'];
    return ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;
  }

  static SyncReport from({
    required List<Map<String, dynamic>> log,
    required DateTime? lastUpdated,
    required DateTime now,
  }) {
    var successful = 0;
    var offline = 0;
    var failed = 0;
    var recovered = 0;
    var recoverySum = 0;
    var recoveryCount = 0;
    DateTime? lastSuccess;
    DateTime? lastFailure;

    for (final entry in log) {
      final outcome = entry['outcome'];
      final at = _time(entry);
      if (outcome == 'synced') {
        successful++;
        if (at != null && (lastSuccess == null || at.isAfter(lastSuccess))) {
          lastSuccess = at;
        }
        final recovery = entry['recoveryTimeMs'];
        if (entry['trigger'] == 'auto_reconnect' || recovery is num) {
          recovered++;
        }
        if (recovery is num && recovery >= 0) {
          recoverySum += recovery.toInt();
          recoveryCount++;
        }
      } else if (outcome == 'queued_offline') {
        offline++;
      } else if (isFailure(outcome)) {
        failed++;
        if (at != null && (lastFailure == null || at.isAfter(lastFailure))) {
          lastFailure = at;
        }
      }
    }

    // The profile's own update time is the most reliable "last synced";
    // the log only reaches the guardian with the next successful sync.
    final newest = [lastUpdated, lastSuccess]
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

    final SyncHealth health;
    if (newest == null) {
      health = SyncHealth.never;
    } else if (now.difference(newest) <= upToDateWindow) {
      health = SyncHealth.upToDate;
    } else {
      health = SyncHealth.delayed;
    }

    return SyncReport(
      attempts: log.length,
      successful: successful,
      offlineRecords: offline,
      failed: failed,
      recoveredAfterOffline: recovered,
      lastSuccess: lastSuccess,
      lastFailure: lastFailure,
      averageRecovery: recoveryCount == 0
          ? null
          : Duration(milliseconds: recoverySum ~/ recoveryCount),
      health: health,
      lastUpdated: newest,
    );
  }

  String get healthLabel => switch (health) {
    SyncHealth.upToDate => 'Up to date',
    SyncHealth.delayed => 'Not synced recently',
    SyncHealth.never => 'Not synced yet',
  };
}
