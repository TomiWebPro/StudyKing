import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show spacedRepetitionServiceProvider;
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';

final _subjectListLogger = const Logger('SubjectListProvider');

final subjectListProvider = FutureProvider<List<Subject>>((ref) async {
  ref.watch(subjectsRevisionProvider);
  try {
    final repo = await ref.watch(subjectsRepositoryProvider.future);
    final result = await repo.getAll();
    return result.requireData(
      logger: _subjectListLogger,
      context: 'Failed to load subject list',
    );
  } on ResultReadError {
    // Already logged with its context by requireData; don't log twice.
    rethrow;
  } catch (e, st) {
    _subjectListLogger.w('Failed to load subject list', e, st);
    rethrow;
  }
});

/// What there is to know about a subject at a glance: how much of it is due,
/// and when it was studied last.
typedef SubjectDigest = ({int due, DateTime? last});

/// Fails as a whole when any of it cannot be read, so that nothing is told to
/// be zero that is not.
final subjectDigestProvider = FutureProvider<Map<String, SubjectDigest>>((
  ref,
) async {
  final subjects = await ref.watch(subjectListProvider.future);
  final sessions = ref.watch(sessionRepositoryProvider);
  final reviews = ref.watch(spacedRepetitionServiceProvider);
  T read<T>(Result<T> result, String what) =>
      result.requireData(logger: _subjectListLogger, context: what);
  return {
    for (final subject in subjects)
      subject.id: (
        due: read(
          await reviews.getSubjectDueCount(subject.id),
          'Failed to load what is due in a subject',
        ),
        last: read(
          await sessions.getBySubject(subject.id),
          'Failed to load the sessions of a subject',
        ).map((session) => session.startTime).fold<DateTime?>(
          null,
          (last, time) => last == null || time.isAfter(last) ? time : last,
        ),
      ),
  };
});

final subjectSessionCountsProvider = FutureProvider<Map<String, int>>((ref) async {
  final subjects = await ref.watch(subjectListProvider.future);
  // Single shared instance from the provider — never constructed per card.
  final sessionRepo = ref.watch(sessionRepositoryProvider);
  final counts = <String, int>{};
  for (final subject in subjects) {
    final sessionResult = await sessionRepo.getBySubject(subject.id);
    if (sessionResult.isFailure || sessionResult.data == null) {
      // A read failure is distinct from "zero sessions": log it and
      // surface it as a provider error instead of coercing to 0.
      _subjectListLogger.w(
        'Failed to load session count for subject ${subject.id}',
        sessionResult.error,
      );
      throw StateError(
        sessionResult.error ?? 'Failed to load session counts',
      );
    }
    counts[subject.id] = sessionResult.data!.length;
  }
  return counts;
});
