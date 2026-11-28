import 'package:flutter/material.dart';

import '../models/daily_goal.dart';
import '../services/period_usage_report.dart';
import '../services/report_export_service.dart';
import '../theme/app_theme.dart';

/// Reports > Usage: the guardian picks Daily, Weekly or Monthly and sees
/// that period's screen time (total, daily average, days over the goal,
/// busiest day, change from the period before) with a bar chart, and can
/// export that period as a PDF.
class PeriodUsageReportCard extends StatefulWidget {
  const PeriodUsageReportCard({
    super.key,
    required this.data,
    required this.onExport,
    this.now,
  });

  /// The child profile document.
  final Map<String, dynamic> data;

  /// Exports the PDF for the chosen period.
  final void Function(ReportPeriod period) onExport;

  /// For tests; defaults to the current time.
  final DateTime? now;

  @override
  State<PeriodUsageReportCard> createState() => _PeriodUsageReportCardState();
}

class _PeriodUsageReportCardState extends State<PeriodUsageReportCard> {
  ReportPeriod _period = ReportPeriod.weekly;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _duration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (h > 0) return m == 0 ? '${h}h' : '${h}h ${m}m';
    if (d.inMinutes > 0) return '${d.inMinutes}m';
    return '${d.inSeconds}s';
  }

  String _date(DateTime d) => '${_months[d.month - 1]} ${d.day}';

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final goal = DailyGoal.durationFor(widget.data);
    final report = PeriodUsageReport.from(
      totals: ReportExportService.weeklyTotals(widget.data, now),
      goal: goal,
      now: now,
      period: _period,
    );
    final theme = Theme.of(context);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionHeader(
            icon: Icons.insert_chart_outlined_rounded,
            iconColor: AppColors.primary,
            title: 'Usage Report',
            trailing: AppPillButton(
              label: 'Export ${_period.label}',
              compact: true,
              icon: Icons.picture_as_pdf_rounded,
              onPressed: () => widget.onExport(_period),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            children: [
              for (final period in ReportPeriod.values)
                ChoiceChip(
                  key: ValueKey('period-${period.name}'),
                  label: Text(period.label),
                  selected: _period == period,
                  onSelected: (_) => setState(() => _period = period),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '${_period.title} (${_date(report.days.first.key)}'
            '${report.days.length > 1 ? ' - ${_date(report.days.last.key)}' : ''})',
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (!report.hasData)
            Text(
              'No screen time synced for this period yet. Each day appears '
              'after the child\'s phone syncs.',
              style: theme.textTheme.bodyMedium,
            )
          else ...[
            Text(
              _duration(report.total),
              style: theme.textTheme.headlineMedium
                  ?.copyWith(fontSize: 22, color: AppColors.primary),
            ),
            Text('Total screen time', style: theme.textTheme.labelSmall),
            const SizedBox(height: AppSpacing.md),
            if (_period != ReportPeriod.daily) ...[
              _bars(report, goal),
              const SizedBox(height: AppSpacing.md),
            ],
            _row(context, 'Daily goal', _duration(goal)),
            if (_period != ReportPeriod.daily) ...[
              _row(context, 'Daily average', _duration(report.dailyAverage!)),
              _row(
                context,
                'Days over the goal',
                '${report.daysOverGoal} of ${report.daysWithData} days',
              ),
              if (report.busiest != null)
                _row(
                  context,
                  'Busiest day',
                  '${_weekdays[report.busiest!.key.weekday - 1]} '
                      '${_date(report.busiest!.key)} - '
                      '${_duration(report.busiest!.value)}',
                ),
              _row(
                context,
                'Days with data',
                '${report.daysWithData} of ${report.days.length}',
              ),
            ] else
              _row(
                context,
                'Goal status',
                report.daysOverGoal > 0 ? 'Over the goal' : 'Within the goal',
              ),
            _row(context, 'Compared with ${_period.previousName}',
                _comparison(report)),
          ],
        ],
      ),
    );
  }

  String _comparison(PeriodUsageReport report) {
    final percent = report.percentVsPrevious;
    if (percent == null) {
      return report.period == ReportPeriod.monthly
          ? 'Not available (the phone keeps 35 days)'
          : 'Not enough data yet';
    }
    if (percent == 0) return 'About the same';
    return '${percent.abs()}% ${percent > 0 ? 'more' : 'less'}';
  }

  Widget _row(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  /// One bar per day, red when over the goal; empty days are grey.
  Widget _bars(PeriodUsageReport report, Duration goal) {
    const height = 90.0;
    var maxMs = goal.inMilliseconds;
    for (final day in report.days) {
      final v = day.value?.inMilliseconds ?? 0;
      if (v > maxMs) maxMs = v;
    }
    if (maxMs <= 0) maxMs = 1;
    final weekly = report.period == ReportPeriod.weekly;
    return SizedBox(
      height: height + (weekly ? 18 : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final day in report.days)
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: weekly ? 4 : 1),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      height: day.value == null
                          ? 3
                          : (height * day.value!.inMilliseconds / maxMs)
                              .clamp(3.0, height)
                              .toDouble(),
                      decoration: BoxDecoration(
                        color: day.value == null
                            ? AppColors.border
                            : (goal > Duration.zero && day.value! > goal)
                            ? AppColors.danger
                            : AppColors.primary,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    if (weekly) ...[
                      const SizedBox(height: 4),
                      Text(
                        _weekdays[day.key.weekday - 1],
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
