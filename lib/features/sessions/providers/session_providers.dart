import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart' show databaseProvider;
import 'package:studyking/core/providers/service_providers.dart' show studentIdProvider;
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';

final sessionRepositoryProvider = Provider<SessionRepository>((ref) {
  return ref.watch(databaseProvider).sessionRepository;
});

/// Shared Daily Study Cap guard for every study surface (#3945).
///
/// The cap reads are stateless, so this uses its own [StudyTimerService]
/// instead of focus mode's active-session instance: no session state is
/// shared, and callers pass the elapsed time of the surface they gate.
final studyCapGuardProvider = Provider<StudyCapGuard>((ref) {
  return StudyCapGuard(
    timerService: StudyTimerService(
      repository: ref.watch(sessionRepositoryProvider),
    ),
  );
});

// Convenience providers wrapping sessionRepositoryProvider for future consumers.
final allSessionsProvider = FutureProvider<Result<List<Session>>>((ref) {
  return ref.watch(sessionRepositoryProvider).getAll();
});

final todayStatsProvider = FutureProvider<Result<Map<String, dynamic>>>((ref) async {
  // Student-scoped read: the sessions box holds every profile's rows, so
  // resolve the current student first and pass it to the repository (#2876).
  final studentId = await ref.watch(studentIdProvider.future);
  // Generic all-types today stats: explicit type: null (#2686). A
  // type-specific summary must use getTodayStats(type: ...) directly.
  return ref
      .watch(sessionRepositoryProvider)
      .getTodayStats(studentId: studentId, type: null);
});
