import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show engagementAdherenceRepoProvider;
import 'package:studyking/core/providers/service_providers.dart'
    show masteryImprovementTrackerProvider;
import 'package:studyking/core/providers/study_progress_provider.dart'
    show studyProgressTrackerProvider;
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/progress_export_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show attemptRepositoryProvider, masteryGraphServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart'
    show topicRepositoryProvider;

/// Dashboard consumers share the one tracker built by
/// [studyProgressTrackerProvider] (core) so the dashboard cannot drift from
/// the session history export or the mentor by wiring a different subset of
/// dependencies (#833, #1743).
final dashboardStudyProgressTrackerProvider = Provider<StudyProgressTracker>((ref) {
  return ref.watch(studyProgressTrackerProvider);
});

final dashboardInstrumentationServiceProvider = Provider<InstrumentationService>((ref) {
  return InstrumentationService(
    adherenceRepository: ref.read(engagementAdherenceRepoProvider),
    improvementTracker: ref.read(masteryImprovementTrackerProvider),
  );
});

final dashboardExportServiceProvider = Provider<ProgressExportService>((ref) {
  return ProgressExportService(
    // Watched: a new language brings a new tracker, and the old one would
    // keep exporting in the previous language (#1743).
    tracker: ref.watch(dashboardStudyProgressTrackerProvider),
    masteryService: ref.read(masteryGraphServiceProvider),
    attemptRepo: ref.read(attemptRepositoryProvider),
    topicRepository: ref.read(topicRepositoryProvider),
  );
});
