import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/question_lookup.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/providers/app_providers.dart' show l10nProvider;
import 'package:studyking/core/providers/service_providers.dart' show studentIdValueProvider;
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show attemptRepositoryProvider, masteryGraphServiceProvider;
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart' show sessionRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

final _studyProgressLogger = const Logger('StudyProgressProvider');

/// The single construction point for every [StudyProgressTracker] (#833,
/// #1743).
///
/// The factory owns the English l10n fallback and, when [ref] is given, keeps
/// the tracker in sync with locale changes. Consumers must go through it
/// instead of hand-wiring their own copy: each copy re-listed the tracker's
/// dependencies, so a missing entry silently dropped a dimension of the
/// progress report in one place but not another.
StudyProgressTracker createStudyProgressTracker({
  required AttemptRepository attemptRepo,
  MasteryGraphService? masteryService,
  SessionRepository? sessionRepo,
  QuestionLookup? questionRepo,
  BadgeService? badgeService,
  AppLocalizations? l10n,
  Ref? ref,
  String debugName = 'StudyProgressTracker',
}) {
  final watchedL10n = l10n ?? ref?.watch(l10nProvider);
  final resolvedL10n = watchedL10n ??
      (() {
        _studyProgressLogger
            .w('l10n unavailable for $debugName, using English fallback');
        return lookupAppLocalizations(const Locale('en'));
      })();
  final tracker = StudyProgressTracker(
    attemptRepo: attemptRepo,
    masteryService: masteryService,
    sessionRepo: sessionRepo,
    questionRepo: questionRepo,
    badgeService: badgeService,
    l10n: resolvedL10n,
  );
  tracker.updateLocalization(resolvedL10n);
  ref?.listen(l10nProvider, (_, next) {
    if (next != null) {
      tracker.updateLocalization(next);
    }
  });
  return tracker;
}

final studyProgressTrackerProvider = Provider<StudyProgressTracker>((ref) {
  return createStudyProgressTracker(
    ref: ref,
    debugName: 'studyProgressTrackerProvider',
    attemptRepo: ref.watch(attemptRepositoryProvider),
    masteryService: ref.watch(masteryGraphServiceProvider),
    sessionRepo: ref.watch(sessionRepositoryProvider),
    questionRepo: ref.watch(questionRepositoryProvider),
  );
});

/// What the student has done in all: sessions, answered questions and time.
typedef StudyTotals = ({int sessions, int questions, Duration time});

/// Null while it is not known, for example because a box cannot be read.
final studyTotalsProvider = FutureProvider.autoDispose<StudyTotals?>((
  ref,
) async {
  final studentId = ref.watch(studentIdValueProvider);
  if (studentId.isEmpty) return null;
  final result = await ref
      .watch(studyProgressTrackerProvider)
      .getOverallStats(studentId);
  final stats = result.data;
  if (result.isFailure || stats == null) {
    _studyProgressLogger.w('Could not read the totals', result.error);
    return null;
  }
  final hours = (stats['totalStudyTimeHours'] as num?) ?? 0;
  return (
    sessions: (stats['sessionCount'] as num?)?.toInt() ?? 0,
    questions: (stats['totalAttempts'] as num?)?.toInt() ?? 0,
    time: Duration(milliseconds: (hours * 3600000).round()),
  );
});
