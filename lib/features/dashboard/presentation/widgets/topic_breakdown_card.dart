import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/section_header.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _AccuracySparkline extends StatelessWidget {
  final List<double> recentAccuracy;
  final Color color;

  const _AccuracySparkline({required this.recentAccuracy, required this.color});

  @override
  Widget build(BuildContext context) {
    if (recentAccuracy.length < 2) return const SizedBox(width: 48, height: 20);
    return SizedBox(
      width: 48,
      height: 20,
      child: CustomPaint(
        painter: _SparklinePainter(data: recentAccuracy, color: color),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> data;
  final Color color;

  _SparklinePainter({required this.data, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path();
    final stepX = size.width / (data.length - 1);
    for (var i = 0; i < data.length; i++) {
      final x = i * stepX;
      final y = size.height - (data[i] * size.height);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SparklinePainter oldDelegate) =>
      data != oldDelegate.data || color != oldDelegate.color;
}

class TopicBreakdownCard extends StatelessWidget {
  final List<MasteryState> allMastery;
  final String Function(String) resolveTopicName;
  final void Function(String topicId)? onTopicTap;

  const TopicBreakdownCard({
    super.key,
    required this.allMastery,
    required this.resolveTopicName,
    this.onTopicTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (allMastery.isEmpty) {
      return Padding(
        padding: ResponsiveUtils.cardPadding(context),
        child: Center(
          child: Text(
            l10n.noTopicDataYet,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final sorted = List<MasteryState>.from(allMastery)
      ..sort((a, b) => a.accuracy.compareTo(b.accuracy));

    return Padding(
      padding: ResponsiveUtils.cardPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(icon: Icons.pie_chart, title: l10n.topicPerformance),
          const Divider(),
          ...sorted.take(10).map((state) => _buildTopicRow(context, state)),
        ],
      ),
    );
  }

  Widget _buildTopicRow(BuildContext context, MasteryState state) {
    final l10n = AppLocalizations.of(context)!;
    final color = _getProgressColor(context, state.accuracy);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: InkWell(
                  onTap: onTopicTap != null
                      ? () => onTopicTap!(state.topicId)
                      : null,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                  child: Text(
                    resolveTopicName(state.topicId),
                    style: Theme.of(context).textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              Text(
                formatPercent(
                  state.accuracy * 100,
                  l10n.localeName,
                  minFractionDigits: 0,
                  maxFractionDigits: 0,
                ),
                style: TextStyle(fontWeight: AppWeight.title, color: color),
              ),
              const SizedBox(width: 4),
              _AccuracySparkline(
                recentAccuracy: state.recentAccuracy,
                color: color,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Semantics(
            label:
                '${formatPercent(state.accuracy * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)} ${l10n.masteryOverview}',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.mark),
              child: LinearProgressIndicator(
                value: state.accuracy,
                minHeight: AppTheme.thinProgressHeight,
                borderRadius: AppTheme.progressRadius,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
          Row(
            children: [
              Text(
                l10n.attemptsCount(state.totalAttempts),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: Theme.of(context).textTheme.labelSmall?.fontSize,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _masteryLabel(context, state.masteryLevel),
                style: TextStyle(
                  fontSize: Theme.of(context).textTheme.labelSmall?.fontSize,
                  color: color,
                  fontWeight: AppWeight.medium,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _masteryLabel(BuildContext context, MasteryLevel level) {
    final l10n = AppLocalizations.of(context);
    const fallback = <MasteryLevel, String>{
      MasteryLevel.novice: 'Novice',
      MasteryLevel.browsing: 'Browsing',
      MasteryLevel.developing: 'Developing',
      MasteryLevel.proficient: 'Proficient',
      MasteryLevel.expert: 'Expert',
    };
    if (l10n == null) return fallback[level] ?? 'Unknown';
    switch (level) {
      case MasteryLevel.novice:
        return l10n.masteryLevelNovice;
      case MasteryLevel.browsing:
        return l10n.masteryLevelBrowsing;
      case MasteryLevel.developing:
        return l10n.masteryLevelDeveloping;
      case MasteryLevel.proficient:
        return l10n.masteryLevelProficient;
      case MasteryLevel.expert:
        return l10n.masteryLevelExpert;
    }
  }

  Color _getProgressColor(BuildContext context, double value) {
    final cs = Theme.of(context).colorScheme;
    if (value >= 0.8) return cs.primary;
    if (value >= 0.6) return cs.tertiary;
    return cs.error;
  }
}
