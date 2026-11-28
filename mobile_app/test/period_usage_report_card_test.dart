import 'package:app/services/daily_usage_history.dart';
import 'package:app/services/period_usage_report.dart';
import 'package:app/services/sync_report.dart';
import 'package:app/widgets/period_usage_report_card.dart';
import 'package:app/widgets/sync_report_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const min = 60000;
  final now = DateTime(2026, 11, 28, 15);
  String key(int daysAgo) =>
      DailyUsageHistory.dayKey(DateTime(2026, 11, 28 - daysAgo));

  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

  testWidgets('guardian can switch between daily, weekly and monthly and export',
      (tester) async {
    ReportPeriod? exported;
    await tester.pumpWidget(wrap(PeriodUsageReportCard(
      data: {
        'dailyGoalMinutes': 120,
        'dailyUsageTotals': {key(0): 60 * min, key(3): 180 * min, key(20): 90 * min},
      },
      now: now,
      onExport: (p) => exported = p,
    )));

    // Weekly by default: today + 3 days ago.
    expect(find.text('Last 7 days (Nov 22 - Nov 28)'), findsOneWidget);
    expect(find.text('4h'), findsOneWidget);
    expect(find.text('1 of 2 days'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('period-daily')));
    await tester.pump();
    expect(find.text('Today (Nov 28)'), findsOneWidget);
    expect(find.text('1h'), findsOneWidget);
    expect(find.text('Within the goal'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('period-monthly')));
    await tester.pump();
    expect(find.text('Last 30 days (Oct 30 - Nov 28)'), findsOneWidget);
    expect(find.text('5h 30m'), findsOneWidget);

    await tester.tap(find.text('Export Monthly'));
    expect(exported, ReportPeriod.monthly);
  });

  testWidgets('sync report card shows status, offline records and failures',
      (tester) async {
    final report = SyncReport.from(
      log: [
        {'outcome': 'queued_offline', 'timestampMs': 1},
        {'outcome': 'failed_timeout', 'timestampMs': 2},
        {'outcome': 'synced', 'trigger': 'auto_reconnect', 'recoveryTimeMs': 3000, 'timestampMs': 3},
      ],
      lastUpdated: now.subtract(const Duration(minutes: 2)),
      now: now,
    );
    await tester.pumpWidget(wrap(SyncReportCard(report: report)));
    expect(find.text('Synchronization Report'), findsOneWidget);
    expect(find.text('Up to date'), findsOneWidget);
    expect(find.text('Saved offline'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('3.0s'), findsOneWidget);
  });
}
