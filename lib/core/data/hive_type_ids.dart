import 'package:studyking/core/data/adapters/learning_preference_adapter.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/dashboard/data/adapters/badge_adapter.dart';
import 'package:studyking/features/flashcards/data/adapters/flashcard_adapters.dart';
import 'package:studyking/features/ingestion/data/adapters/source_adapter.dart';
import 'package:studyking/features/lessons/data/adapters/lesson_adapter.dart';
import 'package:studyking/features/lessons/data/adapters/lesson_block_adapter.dart';
import 'package:studyking/features/planner/data/adapters/engagement_nudge_adapter.dart';
import 'package:studyking/features/planner/data/adapters/milestone_adapter.dart';
import 'package:studyking/features/planner/data/adapters/pending_action_adapter.dart';
import 'package:studyking/features/planner/data/adapters/personal_learning_plan_adapter.dart';
import 'package:studyking/features/planner/data/adapters/plan_adherence_adapter.dart';
import 'package:studyking/features/planner/data/adapters/plan_adherence_model_adapter.dart';
import 'package:studyking/features/planner/data/adapters/plan_advisor_suggestion_adapter.dart';
import 'package:studyking/features/planner/data/adapters/roadmap_adapter.dart';
import 'package:studyking/features/planner/data/adapters/student_availability_adapter.dart';
import 'package:studyking/features/planner/data/adapters/task_adapter.dart';
import 'package:studyking/features/practice/data/adapters/mastery_improvement_adapter.dart';
import 'package:studyking/features/practice/data/adapters/mastery_state_adapter.dart';
import 'package:studyking/features/practice/data/adapters/question_mastery_state_adapter.dart';
import 'package:studyking/features/questions/data/adapters/markscheme_adapter.dart';
import 'package:studyking/features/questions/data/adapters/question_adapter.dart';
import 'package:studyking/features/questions/data/adapters/question_evaluation_adapter.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/settings/data/adapters/user_profile_adapter.dart';
import 'package:studyking/features/settings/data/models/accessibility_preferences.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';
import 'package:studyking/features/subjects/data/adapters/subject_adapter.dart';
import 'package:studyking/features/subjects/data/adapters/topic_adapter.dart';
import 'package:studyking/features/subjects/data/adapters/topic_dependency_adapter.dart';
import 'package:studyking/features/teaching/data/adapters/conversation_message_adapter.dart';
import 'package:studyking/features/teaching/data/adapters/lesson_feedback_adapter.dart';
import 'package:studyking/features/teaching/data/adapters/lesson_recap_adapter.dart';
import 'package:studyking/features/teaching/data/adapters/tutor_session_adapter.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_metric_model.dart';
import 'legacy_type_30.dart';
import 'legacy_type_5.dart';

const int sessionTypeId = 36;

/// Earlier builds used 30 for both schemas. Field zero was a string ID
/// for recaps and a DateTime for metrics. Hive selects the exact recap
/// adapter (45) ahead of this interface for all subsequent writes.
class _CompatibleMetricAdapter extends TypeAdapter<LegacyType30> {
  final _metrics = PlanAdherenceMetricAdapter();
  @override
  int get typeId => _metrics.typeId;
  @override
  LegacyType30 read(BinaryReader reader) {
    final length = reader.readByte();
    final fields = <int, dynamic>{
      for (var i = 0; i < length; i++) reader.readByte(): reader.read(),
    };
    return fields[0] is String
        ? LessonRecapAdapter.fromFields(fields)
        : PlanAdherenceMetricAdapter.fromFields(fields);
  }

  @override
  void write(BinaryWriter writer, LegacyType30 value) =>
      _metrics.write(writer, value as PlanAdherenceMetric);
}

/// Earlier builds used typeId 5 for both the legacy `ProfileData`
/// schema (profile box) and `PendingActionModel` (pending_actions box).
/// The shapes are told apart by field 5/6: a pending action stores a
/// `Map` payload at 5 and a `DateTime` at 6, while a legacy profile
/// stores a `String?` preferred study time at 5 and a `bool`
/// notifications flag at 6. Hive selects the exact adapters (46 for
/// pending actions, 10 for profiles) ahead of this interface for all
/// subsequent writes; the one-shot rewrite in `HiveInitializer`
/// re-persists every legacy frame under its current typeId.
class LegacyType5Adapter extends TypeAdapter<LegacyType5> {
  final _pending = PendingActionModelAdapter();
  final _profile = CompatibleUserProfileAdapter();

  @override
  int get typeId => 5;

  @override
  LegacyType5 read(BinaryReader reader) {
    final length = reader.readByte();
    final fields = <int, dynamic>{
      for (var i = 0; i < length; i++) reader.readByte(): reader.read(),
    };
    return _isLegacyProfile(fields)
        ? CompatibleUserProfileAdapter.fromFields(fields)
        : PendingActionModelAdapter.fromFields(fields);
  }

  static bool _isLegacyProfile(Map<int, dynamic> fields) =>
      fields[6] is bool || fields[5] is String;

  @override
  void write(BinaryWriter writer, LegacyType5 value) {
    if (value is PendingActionModel) {
      _pending.write(writer, value);
    } else if (value is UserProfile) {
      _profile.write(writer, value);
    } else {
      throw StateError(
        'LegacyType5Adapter cannot write ${value.runtimeType}',
      );
    }
  }
}

/// Preserve the concrete generic argument when passing adapters to Hive.
void visitHiveAdapters(void Function<T>(TypeAdapter<T>) visit) {
  visit(LearningPreferenceAdapter());
  visit(StudentAttemptAdapter());
  visit(BadgeModelAdapter());
  visit(FlashcardAdapter());
  visit(StudyGuideAdapter());
  visit(ConceptMapAdapter());
  visit(ConceptNodeAdapter());
  visit(ConceptEdgeAdapter());
  visit(SourceAdapter());
  visit(LessonAdapter());
  visit(LessonBlockAdapter());
  visit(EngagementNudgeModelAdapter());
  visit(MilestoneModelAdapter());
  visit(PendingActionModelAdapter());
  visit(LegacyType5Adapter());
  visit(PersonalLearningPlanAdapter());
  visit(DailyPlanAdapter());
  visit(PlannedTopicAdapter());
  visit(PlanSummaryAdapter());
  visit(PlanRecommendationAdapter());
  visit(_CompatibleMetricAdapter());
  visit(PlanAdherenceModelAdapter());
  visit(PlanAdvisorSuggestionAdapter());
  visit(RoadmapModelAdapter());
  visit(StudentAvailabilityModelAdapter());
  visit(TaskModelAdapter());
  visit(MasteryImprovementMetricAdapter());
  visit(MasteryStateAdapter());
  visit(QuestionMasteryStateAdapter());
  visit(MarkschemeAdapter());
  visit(MarkSchemeStepAdapter());
  visit(QuestionAdapter());
  visit(QuestionEvaluationAdapter());
  visit(EvaluationStepAdapter());
  visit(SessionAdapter());
  visit(AccessibilityPreferencesAdapter());
  visit(SettingsBoxAdapter());
  visit(CompatibleUserProfileAdapter());
  visit(SubjectAdapter());
  visit(TopicAdapter());
  visit(TopicDependencyAdapter());
  visit(ConversationMessageAdapter());
  visit(LessonFeedbackAdapter());
  visit(LessonRecapAdapter());
  visit(TutorSessionAdapter());
}

void validateHiveTypeIds() {
  final seen = <int>{};
  visitHiveAdapters(<T>(TypeAdapter<T> adapter) {
    if (!seen.add(adapter.typeId)) {
      throw StateError(
        'Duplicate Hive ID ${adapter.typeId} on ${adapter.runtimeType}',
      );
    }
  });
}
