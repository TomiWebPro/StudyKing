class HiveBoxNames {
  HiveBoxNames._();

  static const String agentMemory = 'agent_memory';
  static const String answers = 'answers';
  static const String attempts = 'attempts';
  static const String badges = 'badges';
  static const String conversations = 'conversations';
  static const String engagementNudges = 'engagement_nudges';
  static const String focusSessions = 'focus_sessions';
  static const String learningPlans = 'learning_plans';
  static const String planContext = 'plan_context';
  static const String lessonBlocks = 'lessonBlocks';
  static const String lessons = 'lessons';
  static const String masteryStates = 'mastery_states';
  static const String masteryImprovementMetrics = 'mastery_improvement_metrics';
  static const String pendingActions = 'pending_actions';
  static const String planAdherence = 'plan_adherence';
  static const String planAdherenceMetrics = 'plan_adherence_metrics';
  static const String progress = 'progress';
  static const String questions = 'questions';
  static const String questionMasteryStates = 'question_mastery_states';
  static const String questionEvaluations = 'question_evaluations';
  static const String roadmaps = 'roadmaps';
  static const String sessions = 'sessions';
  static const String sessionsTyped = 'sessions_typed';
  static const String sessionDrafts = 'session_drafts';
  static const String settings = 'settings';
  static const String profile = 'profile';
  static const String sources = 'sources';
  static const String subjects = 'subjects';
  static const String tasks = 'tasks';
  static const String topicDependencies = 'topic_dependencies';
  static const String topics = 'topics';
  static const String tutorSessions = 'tutor_sessions';
  static const String studentAvailability = 'student_availability';
  static const String llmTasks = 'llm_tasks';
  static const String llmUsageRecords = 'llm_usage_records';
  static const String examResults = 'exam_results';
  static const String studentId = 'student_id';
  static const String dashboardLayoutPrefs = 'dashboard_layout_prefs';
  static const String planAdvisorSuggestions = 'plan_advisor_suggestions';
  static const String dbVersion = 'db_version';
  static const String flashcards = 'flashcards';
  static const String flashcardReviewStates = 'flashcard_review_states';
  static const String studyGuides = 'study_guides';
  static const String conceptMaps = 'concept_maps';
  static const String learningPreferences = 'learning_preferences';
  // Temporary page text is cleared on sign-out but excluded from backups (#561).
  static const String webScraperCache = 'web_scraper_cache';
  static const String llmResponseCache = 'llm_response_cache';
  static const String lessonFeedback = 'lesson_feedback';
  static const String lessonRecaps = 'lesson_recaps';
  static const String idleTasks = 'idle_tasks';
  static const String bulkIngestionJobs = 'bulk_ingestion_jobs';
  static const String chunkEmbeddings = 'chunk_embeddings';

  /// Internal journal of an in-flight backup restore (#3929).
  ///
  /// Deliberately absent from [allBackupBoxes] and [allStudyDataBoxes]: it is
  /// crash-recovery state for the restore itself, never exported, backed up
  /// or cleared as study data.
  static const String restoreJournal = 'restore_journal';

  /// All boxes included in a full backup (all boxes except those excluded).
  /// `planContext` is included so a restore brings back the active plan
  /// selection; the per-student key is reconciled during import when the
  /// student id changed (see `DataBackupService.applyRestore`).
  static List<String> get allBackupBoxes => [
        agentMemory,
        answers,
        attempts,
        badges,
        bulkIngestionJobs,
        conversations,
        dashboardLayoutPrefs,
        engagementNudges,
        examResults,
        focusSessions,
        flashcards,
        flashcardReviewStates,
        conceptMaps,
        studyGuides,
        idleTasks,
        learningPlans,
        lessonBlocks,
        lessons,
        masteryStates,
        masteryImprovementMetrics,
        pendingActions,
        planAdherence,
        planAdherenceMetrics,
        planAdvisorSuggestions,
        planContext,
        progress,
        profile,
        questions,
        questionMasteryStates,
        questionEvaluations,
        roadmaps,
        sessions,
        sessionsTyped,
        settings,
        sources,
        chunkEmbeddings,
        studentAvailability,
        subjects,
        tasks,
        topicDependencies,
        topics,
        tutorSessions,
        llmTasks,
        llmUsageRecords,
        learningPreferences,
        lessonRecaps,
        lessonFeedback,
      ];

  /// Boxes holding personally identifiable information. They are left out of
  /// a backup entirely when the user chooses "exclude sensitive data":
  /// [profile] stores the student's name, student id, learning goal, preferred
  /// study time, language, avatar and accessibility preferences;
  /// [agentMemory] holds the facts the mentor remembered about the student and
  /// [conversations] the tutor and mentor chat transcripts (#4233).
  ///
  /// The [settings] box is sensitive too, but it is not dropped: credential
  /// material is removed by `DataBackupService.stripSensitiveSettings` while
  /// the restorable preferences (theme, font, prep budget, ...) stay (#2077).
  static List<String> get piiBackupBoxes =>
      [agentMemory, conversations, profile];

  /// All boxes containing study data (excluding settings, profile, and internal metadata).
  /// `planContext` is study data: clearing it removes the dangling active
  /// plan id that would otherwise point at deleted plans.
  static List<String> get allStudyDataBoxes => [
        agentMemory,
        answers,
        attempts,
        badges,
        bulkIngestionJobs,
        conversations,
        engagementNudges,
        examResults,
        focusSessions,
        flashcards,
        flashcardReviewStates,
        conceptMaps,
        studyGuides,
        idleTasks,
        learningPlans,
        lessonBlocks,
        lessons,
        masteryStates,
        masteryImprovementMetrics,
        pendingActions,
        planAdherence,
        planAdherenceMetrics,
        planAdvisorSuggestions,
        planContext,
        progress,
        questions,
        questionMasteryStates,
        questionEvaluations,
        roadmaps,
        sessions,
        sessionsTyped,
        sessionDrafts,
        sources,
        chunkEmbeddings,
        subjects,
        tasks,
        topicDependencies,
        topics,
        tutorSessions,
        studentAvailability,
        llmTasks,
        llmUsageRecords,
        dashboardLayoutPrefs,
        learningPreferences,
        lessonFeedback,
        lessonRecaps,
        llmResponseCache,
        webScraperCache,
      ];
}
