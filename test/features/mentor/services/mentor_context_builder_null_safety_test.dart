import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/mentor/services/mentor_context_builder.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeSessions extends SessionRepository {
  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime d) async =>
      Result.success(const []);
  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async =>
      Result.success(0);
  @override
  Future<Result<Map<String, int>>> getTodayDurationBySubject(
          String studentId) async =>
      Result.success(const {});
  @override
  Future<Result<int>> getConsecutiveStudyDays() async => Result.success(0);
}

class _FakeMastery extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String s,
          {String? subjectId}) async =>
      Result.success(const []);
  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(String s,
          {double threshold = 0.5}) async =>
      Result.success(const []);
}

class _FakePlanner extends PlannerService {
  _FakePlanner()
      : super(
            fixedStudentId: 's1',
            planOrchestrator: _FakeAdherence());
  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async =>
      Result.success(null);
  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async =>
      Result.success(const []);
  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async =>
      Result.success(const []);
  @override
  Future<Result<List<Session>>> getScheduledLessons() async =>
      Result.success(const []);
  @override
  Future<Result<List<Session>>> getMissedLessons() async =>
      Result.success(const []);
}

class _FakeAdherence extends PlanAdherenceOrchestrator {
  @override
  Future<Result<AdherenceDeviation>> checkAdherence(String s) async =>
      Result.success(const AdherenceDeviation());
}

class _FakeTracker extends StudyProgressTracker {
  _FakeTracker()
      : super(
            attemptRepo: AttemptRepository(),
            l10n: lookupAppLocalizations(const Locale('en')));
  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String s) async =>
      Result.success(const {});
}

class _FakeSources extends SourceRepository {
  final List<Source> sources;
  _FakeSources(this.sources);
  @override
  Future<Result<List<Source>>> getByStudent(String s) async =>
      Result.success(sources);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  MentorContextBuilder builder({
    SourceRepository? sources,
    SystemMonitorService? monitor,
    SyllabusFocusService? focus,
    LlmConfiguration? config,
  }) =>
      MentorContextBuilder(
        progressTracker: _FakeTracker(),
        masteryService: _FakeMastery(),
        plannerService: _FakePlanner(),
        sessionRepository: _FakeSessions(),
        sourceRepository: sources,
        localeName: 'en',
        systemMonitor: monitor,
        focusService: focus,
        llmConfig: config,
      );

  group('MentorContextBuilder null-safety', () {
    test('null focus/config/monitor builds without throwing', () async {
      final b = builder();
      final result = await b.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotNull);
    });

    test('malformed topicConfidence does not throw', () async {
      final src = Source(
        id: 'src1',
        title: 'Physics notes',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: 'phys',
        topicId: 't1',
        topicConfidence: 'not-a-number',
      );
      final b = builder(sources: _FakeSources([src]));
      final result = await b.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      // Behavioral: inventory still lists the source, confidence line skipped.
      expect(result.data, contains('Physics notes'));
    });

    test('empty topicConfidence does not throw', () async {
      final src = Source(
        id: 'src1',
        title: 'Chem notes',
        type: SourceType.pdf,
        studentId: 's1',
        subjectId: '',
        topicId: '',
        topicConfidence: '',
      );
      final b = builder(sources: _FakeSources([src]));
      final result = await b.buildContextPrompt();
      expect(result.isSuccess, isTrue);
    });

    test('null networkType monitor degrades gracefully', () async {
      final b = builder(monitor: const _NullNetMonitor());
      final result = await b.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, contains('Device status'));
    });

    test('llm config without backup renders fallback line', () async {
      const config = LlmConfiguration(
        provider: LlmProvider.ollama,
        apiKey: 'k',
      );
      final b = builder(config: config);
      final result = await b.buildContextPrompt();
      expect(result.isSuccess, isTrue);
      expect(result.data, contains('Backup: not configured'));
    });
  });
}

class _NullNetMonitor extends SystemMonitorService {
  const _NullNetMonitor();
  @override
  bool get canRunHeavyPrepNow => false;
  @override
  int get batteryLevel => -1;
  @override
  bool get isCharging => false;
  @override
  double get cpuLoad => -1;
  @override
  bool get isBatterySaver => false;
  @override
  String? get networkType => null;
}
