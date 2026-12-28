import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Localized display names for the boxes that can appear in a backup.
///
/// Keyed by [HiveBoxNames] so adding a box is a one-line change here. The
/// matching test iterates [HiveBoxNames.allBackupBoxes] in every locale, so a
/// box without a name fails CI instead of leaking its raw storage key into the
/// backup dialogs.
Map<String, String> backupBoxDisplayNames(AppLocalizations l10n) => {
      HiveBoxNames.agentMemory: l10n.backupBoxAgentMemory,
      HiveBoxNames.answers: l10n.backupBoxAnswers,
      HiveBoxNames.attempts: l10n.backupBoxAttempts,
      HiveBoxNames.badges: l10n.backupBoxBadges,
      HiveBoxNames.bulkIngestionJobs: l10n.backupBoxBulkIngestionJobs,
      HiveBoxNames.chunkEmbeddings: l10n.backupBoxChunkEmbeddings,
      HiveBoxNames.conceptMaps: l10n.backupBoxConceptMaps,
      HiveBoxNames.conversations: l10n.backupBoxConversations,
      HiveBoxNames.dashboardLayoutPrefs: l10n.backupBoxDashboardLayout,
      HiveBoxNames.dbVersion: l10n.backupBoxDbVersion,
      HiveBoxNames.engagementNudges: l10n.backupBoxEngagementNudges,
      HiveBoxNames.examResults: l10n.backupBoxExamResults,
      HiveBoxNames.flashcards: l10n.backupBoxFlashcards,
      HiveBoxNames.flashcardReviewStates:
          l10n.backupBoxFlashcardReviewStates,
      HiveBoxNames.focusSessions: l10n.backupBoxFocusSessions,
      HiveBoxNames.idleTasks: l10n.backupBoxIdleTasks,
      HiveBoxNames.learningPlans: l10n.backupBoxLearningPlans,
      HiveBoxNames.learningPreferences: l10n.backupBoxLearningPreferences,
      HiveBoxNames.lessonBlocks: l10n.backupBoxLessonBlocks,
      HiveBoxNames.lessonFeedback: l10n.backupBoxLessonFeedback,
      HiveBoxNames.lessonRecaps: l10n.backupBoxLessonRecaps,
      HiveBoxNames.lessons: l10n.backupBoxLessons,
      HiveBoxNames.llmTasks: l10n.backupBoxLlmTasks,
      HiveBoxNames.llmUsageRecords: l10n.backupBoxLlmUsageRecords,
      HiveBoxNames.masteryImprovementMetrics: l10n.backupBoxMasteryImprovementMetrics,
      HiveBoxNames.masteryStates: l10n.backupBoxMasteryStates,
      HiveBoxNames.pendingActions: l10n.backupBoxPendingActions,
      HiveBoxNames.planAdherence: l10n.backupBoxPlanAdherence,
      HiveBoxNames.planAdherenceMetrics: l10n.backupBoxPlanAdherenceMetrics,
      HiveBoxNames.planAdvisorSuggestions: l10n.backupBoxPlanAdvisorSuggestions,
      HiveBoxNames.planContext: l10n.backupBoxPlanContext,
      HiveBoxNames.profile: l10n.backupBoxProfile,
      HiveBoxNames.progress: l10n.backupBoxProgress,
      HiveBoxNames.questionEvaluations: l10n.backupBoxQuestionEvaluations,
      HiveBoxNames.questionMasteryStates: l10n.backupBoxQuestionMasteryStates,
      HiveBoxNames.questions: l10n.backupBoxQuestions,
      HiveBoxNames.roadmaps: l10n.backupBoxRoadmaps,
      HiveBoxNames.sessions: l10n.backupBoxSessions,
      HiveBoxNames.sessionsTyped: l10n.backupBoxSessionsTyped,
      HiveBoxNames.settings: l10n.backupBoxSettings,
      HiveBoxNames.sources: l10n.backupBoxSources,
      HiveBoxNames.studentAvailability: l10n.backupBoxStudentAvailability,
      HiveBoxNames.studentId: l10n.backupBoxStudentId,
      HiveBoxNames.studyGuides: l10n.backupBoxStudyGuides,
      HiveBoxNames.subjects: l10n.backupBoxSubjects,
      HiveBoxNames.tasks: l10n.backupBoxTasks,
      HiveBoxNames.topicDependencies: l10n.backupBoxTopicDependencies,
      HiveBoxNames.topics: l10n.backupBoxTopics,
      HiveBoxNames.tutorSessions: l10n.backupBoxTutorSessions,
    };

/// Localized name for [boxName], falling back to the raw storage key for
/// boxes outside the backup set (for example internal metadata boxes).
String backupBoxDisplayName(AppLocalizations l10n, String boxName) =>
    backupBoxDisplayNames(l10n)[boxName] ?? boxName;
