import 'package:flutter/material.dart';

import '../services/sync_report.dart';
import '../theme/app_theme.dart';

/// Reports > Alerts: the Synchronization Report. Shows whether the
/// child's data is up to date, when it last synced, how many records were
/// saved on the phone while it was offline, and how many sync attempts
/// failed. The per-attempt list stays in the "Synchronization Status"
/// section below it.
class SyncReportCard extends StatelessWidget {
  const SyncReportCard({super.key, required this.report});

  final SyncReport report;

  static String formatTime(DateTime? at) {
    if (at == null) return 'Never';
    final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final m = at.minute.toString().padLeft(2, '0');
    final ampm = at.hour < 12 ? 'AM' : 'PM';
    final month = at.month.toString().padLeft(2, '0');
    final day = at.day.toString().padLeft(2, '0');
    return '$month/$day $h:$m $ampm';
  }

  static String formatDuration(Duration d) {
    if (d.inMinutes >= 1) {
      final s = d.inSeconds.remainder(60);
      return s == 0 ? '${d.inMinutes}m' : '${d.inMinutes}m ${s}s';
    }
    return '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final (color, background, icon) = switch (report.health) {
      SyncHealth.upToDate => (
          AppColors.success,
          AppColors.successBg,
          Icons.cloud_done_rounded,
        ),
      SyncHealth.delayed => (
          AppColors.warning,
          AppColors.warningBg,
          Icons.cloud_off_rounded,
        ),
      SyncHealth.never => (
          AppColors.textSecondary,
          AppColors.surfaceMuted,
          Icons.cloud_queue_rounded,
        ),
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionHeader(
            icon: Icons.sync_alt_rounded,
            iconColor: AppColors.accent,
            title: 'Synchronization Report',
            trailing: AppBadge(
              label: report.healthLabel,
              color: color,
              background: background,
              icon: icon,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _stat(context, '${report.successful}', 'Synced'),
              _stat(context, '${report.offlineRecords}', 'Saved offline'),
              _stat(
                context,
                '${report.failed}',
                'Failed',
                color: report.failed > 0 ? AppColors.danger : null,
              ),
            ],
          ),
          const Divider(height: AppSpacing.xl),
          _row(context, 'Last synced', formatTime(report.lastUpdated)),
          _row(
            context,
            'Offline records delivered later',
            '${report.recoveredAfterOffline}',
          ),
          if (report.averageRecovery != null)
            _row(
              context,
              'Average time to sync after offline',
              formatDuration(report.averageRecovery!),
            ),
          _row(context, 'Last failed attempt', formatTime(report.lastFailure)),
          _row(context, 'Sync attempts recorded', '${report.attempts}'),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'While the child\'s phone is offline, usage is saved on the '
            'phone and sent automatically when the internet returns. '
            'Failed attempts are retried, and they appear here after the '
            'next successful sync.',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  Widget _stat(
    BuildContext context,
    String value,
    String label, {
    Color? color,
  }) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontSize: 22,
            color: color ?? AppColors.primary,
          ),
        ),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    ),
  );

  Widget _row(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        Text(
          value,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}
