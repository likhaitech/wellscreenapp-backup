import 'package:app/services/sync_report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 28, 15);
  int ms(DateTime d) => d.millisecondsSinceEpoch;

  test('counts synced, offline records, failures and recoveries', () {
    final log = <Map<String, dynamic>>[
      {'outcome': 'queued_offline', 'trigger': 'manual', 'timestampMs': ms(DateTime(2026, 11, 28, 9))},
      {'outcome': 'queued_offline', 'trigger': 'manual', 'timestampMs': ms(DateTime(2026, 11, 28, 9, 5))},
      {'outcome': 'failed_timeout', 'trigger': 'manual', 'timestampMs': ms(DateTime(2026, 11, 28, 9, 10))},
      {'outcome': 'failed_exception', 'trigger': 'manual', 'timestampMs': ms(DateTime(2026, 11, 28, 9, 20))},
      {
        'outcome': 'synced',
        'trigger': 'auto_reconnect',
        'recoveryTimeMs': 6000,
        'timestampMs': ms(DateTime(2026, 11, 28, 9, 30)),
      },
      {
        'outcome': 'synced',
        'trigger': 'auto_reconnect',
        'recoveryTimeMs': 2000,
        'timestampMs': ms(DateTime(2026, 11, 28, 14, 55)),
      },
      {'outcome': 'synced', 'trigger': 'manual', 'timestampMs': ms(DateTime(2026, 11, 28, 10))},
    ];
    final report = SyncReport.from(log: log, lastUpdated: null, now: now);
    expect(report.attempts, 7);
    expect(report.successful, 3);
    expect(report.offlineRecords, 2);
    expect(report.failed, 2);
    expect(report.recoveredAfterOffline, 2);
    expect(report.averageRecovery, const Duration(seconds: 4));
    expect(report.lastSuccess, DateTime(2026, 11, 28, 14, 55));
    expect(report.lastFailure, DateTime(2026, 11, 28, 9, 20));
    expect(report.health, SyncHealth.upToDate);
  });

  test('uses the profile update time when it is newer than the log', () {
    final report = SyncReport.from(
      log: const [],
      lastUpdated: DateTime(2026, 11, 28, 14, 50),
      now: now,
    );
    expect(report.lastUpdated, DateTime(2026, 11, 28, 14, 50));
    expect(report.health, SyncHealth.upToDate);
  });

  test('older than 15 minutes is delayed', () {
    final report = SyncReport.from(
      log: const [],
      lastUpdated: DateTime(2026, 11, 28, 14, 40),
      now: now,
    );
    expect(report.health, SyncHealth.delayed);
    expect(report.healthLabel, 'Not synced recently');
  });

  test('never synced', () {
    final report = SyncReport.from(log: const [], lastUpdated: null, now: now);
    expect(report.health, SyncHealth.never);
    expect(report.lastUpdated, isNull);
    expect(report.averageRecovery, isNull);
  });

  test('isFailure only matches failed outcomes', () {
    expect(SyncReport.isFailure('failed_timeout'), isTrue);
    expect(SyncReport.isFailure('failed_exception'), isTrue);
    expect(SyncReport.isFailure('synced'), isFalse);
    expect(SyncReport.isFailure('queued_offline'), isFalse);
    expect(SyncReport.isFailure(null), isFalse);
  });
}
