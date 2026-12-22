import 'dart:async';

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/widgets/widgets.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SubjectStatsTab extends StatefulWidget {
  final String subjectId;
  final SessionRepository? sessionRepository;
  final TopicRepository? topicRepository;
  final MasteryStateRepository? masteryStateRepository;
  final StudentIdService? studentIdService;

  /// Test/preview override for the current student id; when set (and
  /// non-empty) it wins over [studentIdService] / the shared singleton,
  /// avoiding Hive I/O in widget tests (AGENTS.md).
  final String? fixedStudentId;

  const SubjectStatsTab({
    super.key,
    required this.subjectId,
    this.sessionRepository,
    this.topicRepository,
    this.masteryStateRepository,
    this.studentIdService,
    this.fixedStudentId,
  });

  @override
  State<SubjectStatsTab> createState() => _SubjectStatsTabState();
}

class _SubjectStatsTabState extends State<SubjectStatsTab> {
  late Future<List<Session>> _sessionsFuture;
  late Future<_SyllabusProgressData> _syllabusProgressFuture;
  static final Logger _logger = const Logger('SubjectStatsTab');

  @override
  void initState() {
    super.initState();
    _startLoads();
  }

  void _startLoads() {
    _sessionsFuture = _loadSessions();
    _syllabusProgressFuture = _loadSyllabusProgress();
    // The syllabus FutureBuilder is only built after the sessions future
    // completes, so attach an early error handler: otherwise an early
    // syllabus failure is unhandled before that builder subscribes. The
    // error is still delivered to the FutureBuilder when it subscribes.
    unawaited(_syllabusProgressFuture.then((_) {}, onError: (_) {}));
  }

  Future<String> _resolveStudentId() async {
    final fixed = widget.fixedStudentId;
    if (fixed != null && fixed.isNotEmpty) return fixed;
    final studentIdService =
        widget.studentIdService ?? StudentIdService.shared;
    if (widget.studentIdService == null) {
      await studentIdService.init();
    }
    final result = studentIdService.getStudentId();
    final studentId = result.data ?? '';
    if (result.isFailure || studentId.isEmpty) {
      throw Exception(result.error ?? 'Student id unavailable');
    }
    return studentId;
  }

  Future<List<Session>> _loadSessions() async {
    // Scope by the current student as well as the subject (#1774): the
    // sessions box is global, so filtering by subject alone would
    // aggregate every student's sessions into these stats.
    final studentId = await _resolveStudentId();
    final sessionRepo = widget.sessionRepository ?? SessionRepository();
    final result = await sessionRepo.getAll();
    if (result.isFailure) {
      final error = Exception(result.error ?? 'Failed to load sessions');
      _logger.w('Failed to load sessions', error);
      throw error;
    }
    final sessions = result.data ?? [];
    return sessions
        .where(
            (s) => s.subjectId == widget.subjectId && s.studentId == studentId)
        .toList();
  }

  Future<_SyllabusProgressData> _loadSyllabusProgress() async {
    try {
      final topicRepo = widget.topicRepository ?? TopicRepository();
      if (widget.topicRepository == null) {
        await topicRepo.init();
      }
      final topicsResult = await topicRepo.getBySubject(widget.subjectId);
      if (topicsResult.isFailure) {
        throw Exception(topicsResult.error ?? 'Failed to load topics');
      }
      final allTopics = topicsResult.data ?? [];

      if (allTopics.isEmpty) {
        return const _SyllabusProgressData(totalTopics: 0, masteredCount: 0);
      }

      final studentId = await _resolveStudentId();

      final masteryRepo = widget.masteryStateRepository ?? MasteryStateRepository();
      if (widget.masteryStateRepository == null) {
        await masteryRepo.init();
      }
      final masteryResult = await masteryRepo.getAllMasteryStates(studentId);
      if (masteryResult.isFailure) {
        throw Exception(masteryResult.error ?? 'Failed to load mastery states');
      }
      final states = masteryResult.data ?? [];

      final subjectTopicIds = allTopics.map((t) => t.id).toSet();
      final subjectMasteryStates = states
          .where(
            (s) => s.topicId.isNotEmpty && subjectTopicIds.contains(s.topicId),
          )
          .toList();
      final masteredCount = subjectMasteryStates
          .where((s) => s.masteryLevel.index >= MasteryLevel.proficient.index)
          .length;

      return _SyllabusProgressData(totalTopics: allTopics.length, masteredCount: masteredCount);
    } catch (e) {
      _logger.w('Failed to load syllabus progress', e);
      rethrow;
    }
  }

  void _retry() {
    setState(_startLoads);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return FutureBuilder<List<Session>>(
      future: _sessionsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingIndicator();
        }
        if (snapshot.hasError) {
          return Semantics(
            label: l10n.errorOccurred,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
                    const SizedBox(height: 12),
                    Text(l10n.errorOccurred, style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.retry),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final subjectSessions = snapshot.data ?? [];

        final totalSessions = subjectSessions.length;
        final totalQuestions = subjectSessions.fold<int>(
          0,
          (sum, s) => sum + s.questionsAnswered,
        );
        final totalCorrect = subjectSessions.fold<int>(
          0,
          (sum, s) => sum + s.correctAnswers,
        );
        final totalTime = subjectSessions.fold<int>(
          0,
          (sum, s) => sum + s.actualDurationMs,
        );
        final avgScore = totalQuestions > 0
            ? (totalCorrect / totalQuestions * 100)
            : 0.0;

        return SingleChildScrollView(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildStatCard(
                      context,
                      l10n.sessionsLabel,
                      formatDecimal(totalSessions.toDouble(), l10n.localeName),
                      Icons.how_to_vote,
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildStatCard(
                      context,
                      l10n.accuracy,
                      formatPercent(avgScore, l10n.localeName),
                      Icons.star,
                      _scoreColor(context, avgScore),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildStatCard(
                      context,
                      l10n.questionsLabel,
                      formatDecimal(totalQuestions.toDouble(), l10n.localeName),
                      Icons.question_answer,
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildStatCard(
                      context,
                      l10n.time,
                      formatDurationFromContext(
                        context,
                        Duration(milliseconds: totalTime),
                      ),
                      Icons.access_time,
                      Theme.of(context).colorScheme.tertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _buildSectionHeader(context, l10n.practiceProgress),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: ResponsiveUtils.cardPadding(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              l10n.overallScore,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            formatPercent(avgScore, l10n.localeName),
                            style: TextStyle(
                              fontWeight: AppWeight.emphasis,
                              color: _scoreColor(context, avgScore),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: avgScore.isNaN || !avgScore.isFinite ? 0.0 : avgScore / 100,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          _scoreColor(context, avgScore),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.keepPracticing,
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _buildSyllabusProgress(context, l10n),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: AppWeight.emphasis),
          ),
        ),
      ],
    );
  }

  Widget _buildSyllabusProgress(BuildContext context, AppLocalizations l10n) {
    return FutureBuilder<_SyllabusProgressData>(
      future: _syllabusProgressFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingIndicator();
        }
        if (snapshot.hasError) {
          return Semantics(
            label: l10n.errorOccurred,
            child: Card(
              child: Padding(
                padding: ResponsiveUtils.cardPadding(context),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 32, color: Theme.of(context).colorScheme.error),
                    const SizedBox(height: 8),
                    Text(l10n.errorOccurred, style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.retry),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final data = snapshot.data;
        if (data == null || data.totalTopics == 0) {
          return const SizedBox.shrink();
        }

        final progress = data.masteredCount / data.totalTopics;
        final cs = Theme.of(context).colorScheme;
        final barColor = progress >= 0.8
            ? cs.primary
            : progress >= 0.5
                ? cs.tertiary
                : cs.error;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader(context, l10n.syllabusLabel),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: ResponsiveUtils.cardPadding(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            l10n.masteredOfTotal(
                              formatDecimal(
                                data.masteredCount.toDouble(),
                                l10n.localeName,
                                maxFractionDigits: 0,
                              ),
                              formatDecimal(
                                data.totalTopics.toDouble(),
                                l10n.localeName,
                                maxFractionDigits: 0,
                              ),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          formatPercent(progress * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                          style: TextStyle(
                            fontWeight: AppWeight.emphasis,
                            color: barColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 6,
                        backgroundColor: cs.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStatCard(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    Color color,
  ) {
    return MetricCard(label: label, value: value, icon: icon, accent: color);
  }

  Color _scoreColor(BuildContext context, double score) {
    final cs = Theme.of(context).colorScheme;
    if (score >= 80) return cs.primary;
    if (score >= 50) return cs.tertiary;
    return cs.error;
  }
}

class _SyllabusProgressData {
  final int totalTopics;
  final int masteredCount;

  const _SyllabusProgressData({required this.totalTopics, required this.masteredCount});
}
