import 'daily_usage_history.dart';

/// The three report periods a guardian can pick on the Reports screen
/// and in the exported PDF.
enum ReportPeriod { daily, weekly, monthly }

extension ReportPeriodText on ReportPeriod {
  /// Days covered, ending today.
  int get days => switch (this) {
    ReportPeriod.daily => 1,
    ReportPeriod.weekly => 7,
    ReportPeriod.monthly => 30,
  };

  /// Chip label.
  String get label => switch (this) {
    ReportPeriod.daily => 'Daily',
    ReportPeriod.weekly => 'Weekly',
    ReportPeriod.monthly => 'Monthly',
  };

  /// Heading for the period.
  String get title => switch (this) {
    ReportPeriod.daily => 'Today',
    ReportPeriod.weekly => 'Last 7 days',
    ReportPeriod.monthly => 'Last 30 days',
  };

  /// What the period before this one is called.
  String get previousName => switch (this) {
    ReportPeriod.daily => 'yesterday',
    ReportPeriod.weekly => 'the 7 days before',
    ReportPeriod.monthly => 'the 30 days before',
  };
}

/// A daily, weekly or monthly usage report built from the per-day totals
/// the child's phone syncs (`dailyUsageTotals`). Pure, so it is unit
/// tested. A day with no reading stays empty: nothing is estimated.
class PeriodUsageReport {
  const PeriodUsageReport({
    required this.period,
    required this.days,
    required this.total,
    required this.daysWithData,
    required this.dailyAverage,
    required this.daysOverGoal,
    required this.busiest,
    required this.previousTotal,
    required this.percentVsPrevious,
  });

  final ReportPeriod period;

  /// Oldest first, ending today. Null = no reading for that day.
  final List<MapEntry<DateTime, Duration?>> days;
  final Duration total;
  final int daysWithData;
  final Duration? dailyAverage;
  final int daysOverGoal;
  final MapEntry<DateTime, Duration>? busiest;

  /// Total of the period just before this one, when the phone still has
  /// those days (it keeps [DailyUsageHistory.keepDays] days), and the
  /// change in percent (+20 = 20% more). Null when it can't be compared.
  final Duration? previousTotal;
  final int? percentVsPrevious;

  bool get hasData => daysWithData > 0;

  /// The [count] days ending [end], oldest first.
  static List<MapEntry<DateTime, Duration?>> daysEnding(
    Map<String, int> totals,
    DateTime end,
    int count,
  ) {
    final last = DateTime(end.year, end.month, end.day);
    return List.generate(count, (index) {
      final day = DateTime(last.year, last.month, last.day - (count - 1) + index);
      final ms = totals[DailyUsageHistory.dayKey(day)];
      return MapEntry<DateTime, Duration?>(
        day,
        ms == null ? null : Duration(milliseconds: ms),
      );
    });
  }

  static PeriodUsageReport from({
    required Map<String, int> totals,
    required Duration goal,
    required DateTime now,
    required ReportPeriod period,
  }) {
    final count = period.days;
    final days = daysEnding(totals, now, count);
    var totalMs = 0;
    var withData = 0;
    var overGoal = 0;
    MapEntry<DateTime, Duration>? busiest;
    for (final day in days) {
      final value = day.value;
      if (value == null) continue;
      withData++;
      totalMs += value.inMilliseconds;
      if (goal > Duration.zero && value > goal) overGoal++;
      if (busiest == null || value > busiest.value) {
        busiest = MapEntry(day.key, value);
      }
    }

    // The period before: only compared when every one of its days is
    // still kept on the phone, and it has at least one reading.
    Duration? previousTotal;
    int? percent;
    final today = DateTime(now.year, now.month, now.day);
    if (count * 2 <= DailyUsageHistory.keepDays) {
      final previousEnd = DateTime(today.year, today.month, today.day - count);
      final previous = daysEnding(totals, previousEnd, count);
      final readings = previous.where((d) => d.value != null).toList();
      if (readings.isNotEmpty) {
        final ms = readings.fold<int>(0, (s, d) => s + d.value!.inMilliseconds);
        previousTotal = Duration(milliseconds: ms);
        if (ms > 0 && withData > 0) {
          percent = ((totalMs - ms) * 100 / ms).round();
        }
      }
    }

    return PeriodUsageReport(
      period: period,
      days: days,
      total: Duration(milliseconds: totalMs),
      daysWithData: withData,
      dailyAverage: withData == 0
          ? null
          : Duration(milliseconds: totalMs ~/ withData),
      daysOverGoal: overGoal,
      busiest: busiest,
      previousTotal: previousTotal,
      percentVsPrevious: percent,
    );
  }
}
