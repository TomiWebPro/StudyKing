import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/prep_budget_repository.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/planner/data/repositories/advisor_suggestions_repository.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';

void main() {
  test('repositories share boxes across repeated initialization', () async {
    final dir = await Directory.systemTemp.createTemp();
    Hive.init(dir.path);
    addTearDown(() async {
      await HiveInitializer.closeAll();
      await dir.delete(recursive: true);
    });
    expect((await LessonFeedbackRepository().getReported()).isFailure, isTrue);
    await HiveInitializer.initialize();
    final inits = <Future<dynamic> Function()>[
      AttemptRepository().init,
      EngagementNudgeRepository().init,
      MasteryStateRepository().init,
      PlanAdherenceRepository().init,
      QuestionMasteryStateRepository().init,
      SessionRepository().init,
      TopicRepository().init,
      PrepBudgetRepository().init,
      BadgeRepository().init,
      ConceptMapRepository().init,
      FlashcardRepository().init,
      StudyGuideRepository().init,
      FocusSessionRepository().init,
      SourceRepository().init,
      LessonRepository().init,
      AdvisorSuggestionsRepository().init,
      PendingActionRepository().init,
      PlanContextRepository().init,
      PlanRepository().init,
      RoadmapRepository().init,
      StudentAvailabilityRepository().init,
      MasteryGraphRepository().init,
      QuestionEvaluationRepository().init,
      TopicDependencyRepository().init,
      QuestionRepository().init,
      SettingsRepository().init,
      SubjectRepository().init,
      ConversationRepository().init,
      LessonFeedbackRepository().init,
      LessonRecapRepository().init,
      TutorSessionRepository().init,
    ];
    for (final init in inits) {
      for (var i = 0; i < 2; i++) {
        final result = await init();
        if (result is Result) {
          expect(result.isSuccess, isTrue, reason: '$init: ${result.error}');
        }
      }
    }
    await HiveInitializer.closeAll();
    expect(Hive.isBoxOpen('topics'), isFalse);
  });
}
