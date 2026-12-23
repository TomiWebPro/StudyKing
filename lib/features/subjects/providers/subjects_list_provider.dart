import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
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
