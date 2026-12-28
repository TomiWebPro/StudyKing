import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

class TopicDetailArgs {
  final String topicId;
  final String studentId;

  const TopicDetailArgs({
    required this.topicId,
    required this.studentId,
  });
}

class TopicDetailScreen extends ConsumerStatefulWidget {
  final String topicId;
  final String studentId;

  const TopicDetailScreen({
    super.key,
    required this.topicId,
    required this.studentId,
  });

  @override
  ConsumerState<TopicDetailScreen> createState() => _TopicDetailScreenState();
}

class _TopicDetailScreenState extends ConsumerState<TopicDetailScreen> {
  static final Logger _logger = const Logger('TopicDetailScreen');

  bool _isStarting = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final allMasteryAsync =
        ref.watch(dashboardAllMasteryProvider(widget.studentId));
    final topicNamesAsync =
        ref.watch(dashboardTopicNamesProvider(widget.studentId));
    final topicName = topicNamesAsync.valueOrNull?[widget.topicId] ??
        widget.topicId;

    return Scaffold(
      appBar: AppBar(
        title: N77Head(topicName),
        actions: [
          IconButton(
            icon: const Icon(Icons.play_arrow),
            tooltip: l10n.practiceThisTopic,
            onPressed: _isStarting ? null : _startPractice,
          ),
        ],
      ),
      body: allMasteryAsync.when(
        loading: () => const Center(child: LoadingIndicator()),
        error: (e, _) =>
            Center(child: Text(l10n.errorLoadingSourceWithDetail('$e'))),
        data: (allMastery) {
          final state = allMastery
              .where((s) => s.topicId == widget.topicId)
              .firstOrNull;
          if (state == null) {
            return EmptyStateWidget(
                icon: Icons.insights, title: l10n.noTopicDataYet);
          }
          return _TopicDetailBody(
            state: state,
            topicName: topicName,
            onPractice: _isStarting ? null : _startPractice,
          );
        },
      ),
    );
  }

  Future<void> _startPractice() async {
    if (_isStarting) return;
    setState(() => _isStarting = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      final masteryService = ref.read(masteryGraphServiceProvider);
      await masteryService.init();
      if (!mounted) return;
      final allMastery = await ref
          .read(dashboardAllMasteryProvider(widget.studentId).future);
      if (!mounted) return;
      final state = allMastery
          .where((s) => s.topicId == widget.topicId)
          .firstOrNull;
      if (state == null) {
        // The Play button is reachable from the empty state too: give
        // feedback instead of silently doing nothing (#2554).
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.noTopicDataYet)),
        );
        return;
      }
      final questionRepo = ref.read(questionRepositoryProvider);
      final questionsResult = await questionRepo.getAll();
      if (!mounted) return;
      if (questionsResult.isFailure) {
        // A failed read must not look like an empty question bank (#2554).
        _logger.w(
          'Failed to load questions for topic practice',
          questionsResult.error,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.failedToLoadQuestions),
            action: SnackBarAction(
              label: l10n.retry,
              onPressed: _startPractice,
            ),
          ),
        );
        return;
      }
      final allQuestions = questionsResult.requireData();
      final topicQuestions =
          allQuestions.where((q) => q.topicId == widget.topicId).toList();
      if (topicQuestions.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.noQuestionsAvailable)),
        );
        return;
      }
      final scorer = ref.read(readinessScorerProvider);
      final scoredResult = await scorer.scoreQuestions(topicQuestions);
      if (!mounted) return;
      if (scoredResult.isFailure) {
        _logger.w('Failed to score topic questions', scoredResult.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.failedToStartPractice)),
        );
        return;
      }
      final scored = scoredResult.data!;
      final orderedIds = scored.map((s) => s.question.id).toList();
      await Navigator.pushNamed(
        context,
        AppRoutes.practiceSession,
        arguments: PracticeSessionArgs(
          subjectId: topicQuestions.first.subjectId,
          topicId: widget.topicId,
          orderedQuestionIds: orderedIds,
          questionCount: orderedIds.length,
        ),
      );
    } catch (e, stackTrace) {
      _logger.w('Failed to start practice session', e, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.failedToStartPractice)),
      );
    } finally {
      if (mounted) setState(() => _isStarting = false);
    }
  }
}

class _TopicDetailBody extends StatelessWidget {
  final MasteryState state;
  final String topicName;
  final VoidCallback? onPractice;

  const _TopicDetailBody({
    required this.state,
    required this.topicName,
    required this.onPractice,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final narrow = N77Style.maybeOf(context) != null &&
        ResponsiveUtils.breakpointOf(context).isXs;
    final level = _buildStatBox(context, l10n.masteryLevel,
        _masteryLevelLabel(l10n, state.masteryLevel),
        _levelColor(state.masteryLevel, context));

    return SingleChildScrollView(
      padding: ResponsiveUtils.screenPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A word is longer than a number: on a phone it gets half the width.
          _statRow(context, [
            _buildStatCard(context, l10n.accuracy,
                formatPercentWhole(state.accuracy * 100, l10n.localeName),
                _accuracyColor(state.accuracy, context)),
            if (narrow) level,
          ]),
          const SizedBox(height: 12),
          _statRow(context, [
            _buildStatBox(context, l10n.totalAttempts, formatDecimal(state.totalAttempts.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                _levelColor(state.masteryLevel, context)),
            _buildStatBox(context, l10n.correctAnswers, formatDecimal(state.correctAttempts.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                cs.primary),
            if (!narrow) level,
          ]),
          const SizedBox(height: 12),
          _statRow(context, [
            _buildStatBox(context, l10n.currentStreak, formatDecimal(state.currentStreak.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                cs.tertiary),
            _buildStatBox(context, l10n.bestStreak, formatDecimal(state.bestStreak.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                cs.primary),
            _buildStatBox(context, l10n.readiness,
                formatPercentWhole((state.readinessScore * 100).roundToDouble(), l10n.localeName),
                cs.tertiary),
          ]),
          const SizedBox(height: 12),
          _statRow(context, [
            _buildStatBox(context, l10n.confidence,
                formatPercentWhole((state.confidenceTrend * 100).roundToDouble(), l10n.localeName),
                cs.primary),
            _buildStatBox(context, l10n.forgettingRisk,
                formatPercentWhole((state.forgettingRisk * 100).roundToDouble(), l10n.localeName),
                cs.error),
            _buildStatBox(context, l10n.reviewUrgency,
                formatPercentWhole((state.reviewUrgency * 100).roundToDouble(), l10n.localeName),
                state.reviewUrgency > 0.7 ? cs.error : cs.tertiary),
          ]),
          const SizedBox(height: 12),
          // A never-attempted topic has no attempt date to show: the state's
          // lastAttempt is the epoch sentinel (#2450), not a real attempt.
          if (state.totalAttempts > 0) ...[
            _buildInfoRow(context, l10n.lastAttempted,
                formatDate(state.lastAttempt, l10n: l10n)),
            const SizedBox(height: 4),
          ],
          _buildInfoRow(context, l10n.lastUpdated,
              formatDate(state.lastUpdated, l10n: l10n)),
          if (state.recentAccuracy.length >= 2) ...[
            const SizedBox(height: 16),
            Text(l10n.accuracyTrend, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            _buildTrendChart(context),
          ],
          const SizedBox(height: 24),
          N77Key.or(
            context,
            FilledButton.icon(
              onPressed: onPractice,
              icon: const Icon(Icons.play_arrow),
              label: Text(l10n.practiceThisTopic),
            ),
          ),
        ],
      ),
    );
  }

  Color _accuracyColor(double accuracy, BuildContext context) {
    return AppTheme.progressColor(accuracy, context);
  }

  Color _levelColor(MasteryLevel level, BuildContext context) {
    return AppTheme.masteryColor(_masteryValue(level), context);
  }

  double _masteryValue(MasteryLevel level) {
    switch (level) {
      case MasteryLevel.novice:
      case MasteryLevel.browsing:
        return 0.0;
      case MasteryLevel.developing:
        return 0.4;
      case MasteryLevel.proficient:
        return 0.7;
      case MasteryLevel.expert:
        return 1.0;
    }
  }

  String _masteryLevelLabel(AppLocalizations l10n, MasteryLevel level) {
    switch (level) {
      case MasteryLevel.novice: return l10n.masteryLevelNovice;
      case MasteryLevel.browsing: return l10n.masteryLevelBrowsing;
      case MasteryLevel.developing: return l10n.masteryLevelDeveloping;
      case MasteryLevel.proficient: return l10n.masteryLevelProficient;
      case MasteryLevel.expert: return l10n.masteryLevelExpert;
    }
  }

  Widget _statRow(BuildContext context, List<Widget> boxes) {
    if (N77Style.maybeOf(context) != null) {
      // Plates beside each other are of one height.
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [for (final box in boxes) Expanded(child: box)],
        ),
      );
    }
    return Row(
        // Figures share their hairline, also where a label takes two lines.
        crossAxisAlignment: R99Style.maybeOf(context) == null
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        spacing: 8,
        children: [for (final box in boxes) Expanded(child: box)],
      );
  }

  Widget _buildStatCard(BuildContext context, String label, String value, Color color) {
    if (N77Style.maybeOf(context) case final city?) {
      return SizedBox(
        width: double.infinity,
        child: N77Figure(
          style: city,
          value: value,
          label: label,
          color: color,
          scale: 1.5,
        ),
      );
    }
    if (R99Style.maybeOf(context) case final archive?) {
      return SizedBox(
        width: double.infinity,
        child: R99Figure(
          style: archive,
          value: value,
          label: label,
          color: color,
          scale: 1.5,
        ),
      );
    }
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  )),
                  const SizedBox(height: 4),
                  Text(value, style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: AppWeight.emphasis,
                    color: color,
                  )),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatBox(BuildContext context, String label, String value, Color color) {
    if (N77Style.maybeOf(context) case final city?) {
      return N77Figure(style: city, value: value, label: label);
    }
    if (R99Style.maybeOf(context) case final archive?) {
      return R99Figure(
        style: archive,
        value: value,
        label: label,
        scale: 0.8,
      );
    }
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          children: [
            Text(value, style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: AppWeight.emphasis,
              color: color,
            )),
            const SizedBox(height: 2),
            Text(label, style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Wrap(
      children: [
        Text('$label: ', style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: AppWeight.medium,
        )),
        Text(value, style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: AppWeight.medium,
        )),
      ],
    );
  }

  Widget _buildTrendChart(BuildContext context) {
    final data = state.recentAccuracy;
    final l10n = AppLocalizations.of(context)!;
    final correct = data.where((value) => value >= 0.5).length;
    final percent = formatPercentWhole(correct / data.length * 100, l10n.localeName);
    final last = formatPercentWhole(data.last * 100, l10n.localeName);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Semantics(
          label: l10n.accuracyTrendSummary(data.length, correct, percent, last),
          child: ExcludeSemantics(
            child: SizedBox(
              height: 120,
              child: CustomPaint(
                size: Size.infinite,
                painter: _DetailSparklinePainter(data: data, color: AppTheme.progressColor(state.accuracy, context)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailSparklinePainter extends CustomPainter {
  final List<double> data;
  final Color color;

  _DetailSparklinePainter({required this.data, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.3),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final path = Path();
    final fillPath = Path();
    final stepX = size.width / (data.length - 1);
    for (var i = 0; i < data.length; i++) {
      final x = i * stepX;
      final y = size.height - (data[i] * size.height);
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();
    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_DetailSparklinePainter oldDelegate) => data != oldDelegate.data;
}
