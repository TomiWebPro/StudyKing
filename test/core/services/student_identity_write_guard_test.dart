import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ratchet for #2208 (architect CONVERGE, `empty-student-id-fallback`).
///
/// A failed [StudentIdService.getStudentId] used to collapse to `''` and be
/// persisted as a valid-looking owner. Write paths now use
/// `requireStudentId()` and abort with a surfaced error; the remaining
/// occurrences below are read/display sites tracked by the issue.
///
/// This test fails on any NEW `.getStudentId().data ??` occurrence and on
/// any increase per file, so the `?? ''` fallback cannot spread while the
/// rest of the sites are migrated. Remove entries as they are fixed.
const Map<String, int> _remainingFallbackSites = {
  'lib/core/routes/app_router.dart': 2,
  'lib/core/services/study_progress_tracker.dart': 3,
  'lib/features/ingestion/presentation/upload_screen.dart': 1,
  'lib/features/mentor/presentation/mentor_screen.dart': 1,
  'lib/features/mentor/services/tools/create_practice_session_tool.dart': 2,
  'lib/features/mentor/services/tools/get_adherence_trends_tool.dart': 1,
  'lib/features/mentor/services/tools/get_lesson_history_tool.dart': 1,
  'lib/features/mentor/services/tools/get_student_stats_tool.dart': 1,
  'lib/features/mentor/services/tools/get_syllabus_structure_tool.dart': 1,
  'lib/features/mentor/services/tools/get_weak_topics_tool.dart': 1,
  'lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart': 1,
  'lib/features/mentor/services/tools/read_source_content_tool.dart': 2,
  'lib/features/mentor/services/tools/refresh_mastery_tool.dart': 1,
  'lib/features/mentor/services/tools/review_mistakes_tool.dart': 1,
  'lib/features/mentor/services/tools/revisit_sources_tool.dart': 1,
  'lib/features/mentor/services/tools/search_sources_tool.dart': 1,
  'lib/features/planner/presentation/widgets/subject_progress_tabs.dart': 1,
  'lib/features/planner/services/personal_learning_plan_service.dart': 1,
  'lib/features/planner/services/planner_service.dart': 1,
  'lib/features/practice/presentation/screens/practice_screen.dart': 5,
  'lib/features/practice/presentation/screens/practice_session_screen.dart': 1,
  'lib/features/practice/services/exam_session_service.dart': 1,
  'lib/features/practice/services/practice_data_service.dart': 1,
  'lib/features/practice/services/readiness_scorer.dart': 1,
  'lib/features/sessions/presentation/session_history_screen.dart': 1,
  'lib/features/sessions/presentation/session_tracker_screen.dart': 1,
  'lib/features/sessions/services/study_timer_service.dart': 1,
  'lib/features/settings/presentation/settings_screen.dart': 1,
  'lib/features/subjects/presentation/subject_detail_screen.dart': 1,
  'lib/features/teaching/presentation/tutor_screen.dart': 1,
  'lib/main.dart': 1,
};

void main() {
  test('no new empty-student-id fallbacks outside the tracked baseline', () {
    final pattern = RegExp(r'\.getStudentId\(\)\.data \?\?');
    final counts = <String, int>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final matches = pattern.allMatches(entity.readAsStringSync()).length;
      if (matches > 0) counts[entity.path] = matches;
    }

    expect(
      counts,
      _remainingFallbackSites,
      reason: 'Use requireStudentId() and handle the Result instead of '
          'collapsing a failed identity read to an empty id (#2208). If you '
          'fixed a site, lower the baseline; never raise it.',
    );
  });
}
