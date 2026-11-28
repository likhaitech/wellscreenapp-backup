import 'package:app/services/daily_usage_history.dart';
import 'package:app/services/period_usage_report.dart';
import 'package:app/services/report_export_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const min = 60000;
  final now = DateTime(2026, 11, 28, 15);
  String key(int daysAgo) =>
      DailyUsageHistory.dayKey(DateTime(2026, 11, 28 - daysAgo));
  const goal = Duration(minutes: 120);

  test('daily report covers only today and compares with yesterday', () {
    final report = PeriodUsageReport.from(
      totals: {key(0): 150 * min, key(1): 100 * min},
      goal: goal,
      now: now,
      period: ReportPeriod.daily,
    );
    expect(report.days.length, 1);
    expect(report.days.single.key, DateTime(2026, 11, 28));
    expect(report.total, const Duration(minutes: 150));
    expect(report.daysOverGoal, 1);
    expect(report.previousTotal, const Duration(minutes: 100));
    expect(report.percentVsPrevious, 50);
  });

  test('weekly report: total, average, days over goal, busiest, previous week', () {
    final report = PeriodUsageReport.from(
      totals: {
        key(0): 60 * min,
        key(2): 180 * min,
        key(6): 120 * min,
        key(7): 300 * min, // previous week
        key(13): 60 * min, // previous week
        key(14): 999 * min, // outside both weeks
      },
      goal: goal,
      now: now,
      period: ReportPeriod.weekly,
    );
    expect(report.days.length, 7);
    expect(report.days.first.key, DateTime(2026, 11, 22));
    expect(report.days.last.key, DateTime(2026, 11, 28));
    expect(report.daysWithData, 3);
    expect(report.total, const Duration(minutes: 360));
    expect(report.dailyAverage, const Duration(minutes: 120));
    expect(report.daysOverGoal, 1); // 180; 120 is equal, not over
    expect(report.busiest!.key, DateTime(2026, 11, 26));
    expect(report.previousTotal, const Duration(minutes: 360));
    expect(report.percentVsPrevious, 0);
  });

  test('monthly report covers 30 days and has no previous month', () {
    final report = PeriodUsageReport.from(
      totals: {key(0): 60 * min, key(29): 200 * min, key(30): 500 * min},
      goal: goal,
      now: now,
      period: ReportPeriod.monthly,
    );
    expect(report.days.length, 30);
    expect(report.days.first.key, DateTime(2026, 10, 30));
    expect(report.total, const Duration(minutes: 260));
    expect(report.daysWithData, 2);
    expect(report.daysOverGoal, 1);
    expect(report.previousTotal, isNull);
    expect(report.percentVsPrevious, isNull);
  });

  test('no data: nothing is estimated', () {
    final report = PeriodUsageReport.from(
      totals: const {},
      goal: goal,
      now: now,
      period: ReportPeriod.weekly,
    );
    expect(report.hasData, isFalse);
    expect(report.dailyAverage, isNull);
    expect(report.days.every((d) => d.value == null), isTrue);
  });

  test('period days across a month boundary', () {
    final days = PeriodUsageReport.daysEnding(const {}, DateTime(2026, 12, 2), 7);
    expect(days.first.key, DateTime(2026, 11, 26));
    expect(days.last.key, DateTime(2026, 12, 2));
  });

  for (final period in ReportPeriod.values) {
    test('the ${period.label.toLowerCase()} PDF is a valid PDF', () async {
      final data = <String, dynamic>{
        'name': 'Ana',
        'dailyGoalMinutes': 120,
        'dailyUsageTotals': {key(1): 150 * min, key(9): 60 * min, key(25): 90 * min},
        'usageReportUpdatedAt': Timestamp.fromDate(now),
        'latestUsageReport': {'totalUsageDurationMs': 45 * min},
        'syncLog': [
          {'outcome': 'queued_offline', 'trigger': 'manual', 'timestampMs': 1},
          {'outcome': 'failed_timeout', 'trigger': 'manual', 'timestampMs': 2},
          {'outcome': 'synced', 'trigger': 'auto_reconnect', 'recoveryTimeMs': 4000, 'timestampMs': 3},
        ],
      };
      final bytes =
          await ReportExportService.buildReport(data, now, period: period).save();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  }
}
