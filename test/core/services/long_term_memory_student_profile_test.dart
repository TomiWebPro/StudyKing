import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';
import 'package:studyking/core/data/repositories/student_profile_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/core/services/student_profile_service.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';

class _FakeAgentMemoryStore extends AgentMemoryStore {
  final Map<String, String> _store = {};
  final Map<String, String> _summaries = {};
  final Map<String, List<String>> _lists = {};

  @override
  bool get isInitialized => true;

  @override
  Future<void> init() async {}

  @override
  Future<Result<void>> rememberFact(
      String studentId, String key, String value) async {
    _store['agent_fact_${studentId}_$key'] = value;
    return Result.success(null);
  }

  @override
  String? recallFact(String studentId, String key) {
    return _store['agent_fact_${studentId}_$key'];
  }

  @override
  Future<Result<void>> storeSessionSummary(
      String studentId, String sessionId, String summary) async {
    _summaries['agent_session_${studentId}_$sessionId'] = summary;
    _lists.putIfAbsent('agent_sessions_$studentId', () => []);
    if (!_lists['agent_sessions_$studentId']!.contains(sessionId)) {
      _lists['agent_sessions_$studentId']!.add(sessionId);
    }
    return Result.success(null);
  }

  @override
  String? getSessionSummary(String studentId, String sessionId) {
    return _summaries['agent_session_${studentId}_$sessionId'];
  }

  @override
  List<String> getSessionIds(String studentId) {
    return _lists['agent_sessions_$studentId'] ?? [];
  }
}

class _FakePendingRepo extends PendingActionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PendingActionModel>>> getPending(
      String studentId) async {
    return Result.success(<PendingActionModel>[]);
  }
}

class _FakeProfileRepo extends StudentProfileRepository {
  final Map<String, StudentProfileModel> _store = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    return Result.success(_store[studentId]);
  }

  @override
  Future<Result<void>> saveProfile(StudentProfileModel profile) async {
    _store[profile.studentId] = profile;
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearProfile(String studentId) async {
    _store.remove(studentId);
    return Result.success(null);
  }
}

/// Profile service whose failure modes can be switched per test so the
/// LongTermMemory best-effort branches (log-and-continue, log-and-fail)
/// are exercised without touching Hive.
class _ControllableProfileService extends StudentProfileService {
  bool initThrows = false;
  bool updateThrows = false;
  bool updateFails = false;
  bool getThrows = false;
  bool getFails = false;
  bool clearThrows = false;
  bool clearFails = false;

  _ControllableProfileService()
      : super(repository: _FakeProfileRepo());

  @override
  Future<Result<void>> init() async {
    if (initThrows) throw StateError('simulated profile init failure');
    return super.init();
  }

  @override
  Future<Result<StudentProfileModel>> updateFromSummary({
    required String studentId,
    required String summary,
  }) async {
    if (updateThrows) throw StateError('simulated profile update failure');
    if (updateFails) return Result.failure('simulated profile update failure');
    return super.updateFromSummary(studentId: studentId, summary: summary);
  }

  @override
  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    if (getThrows) throw StateError('simulated profile read failure');
    if (getFails) return Result.failure('simulated profile read failure');
    return super.getProfile(studentId);
  }

  @override
  Future<Result<void>> clearProfile(String studentId) async {
    if (clearThrows) throw StateError('simulated profile clear failure');
    if (clearFails) return Result.failure('simulated profile clear failure');
    return super.clearProfile(studentId);
  }
}

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
          ),
        );

  String summaryResponse = 'My goal is to learn Chemistry in 60 days. Fatigue level is medium.';

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async {
    return Result.success(summaryResponse);
  }
}

void main() {
  group('LongTermMemory structured profile writer', () {
    test('storeSessionSummary evolves the profile (behavioral)', () async {
      final profileRepo = _FakeProfileRepo();
      final service = StudentProfileService(repository: profileRepo);
      final ltm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FakePendingRepo(),
        profileService: service,
      );
      await ltm.init();

      await ltm.storeSessionSummary(
        'stu-1',
        'sess-1',
        'My goal is to learn Chemistry in 60 days. I prefer visual diagrams.',
      );

      final profile = await ltm.getStructuredProfile('stu-1');
      expect(profile.isSuccess, isTrue);
      expect(profile.data, isNotNull);
      expect(profile.data!.goals.any((g) => g.contains('Chemistry')), isTrue);
      expect(profile.data!.preferredMethods, contains('visual'));

      final prompt = await ltm.getStructuredProfilePrompt('stu-1');
      expect(prompt.isSuccess, isTrue);
      expect(prompt.data, contains('Student profile'));
      expect(prompt.data, contains('Chemistry'));
    });

    test('generateAndStoreSummary stores summary and evolves profile',
        () async {
      final profileRepo = _FakeProfileRepo();
      final service = StudentProfileService(repository: profileRepo);
      final ltm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FakePendingRepo(),
        profileService: service,
      );
      await ltm.init();

      final summary = await ltm.generateAndStoreSummary(
        llmService: _FakeLlmService(),
        modelId: 'm',
        studentId: 'stu-2',
        sessionId: 'sess-9',
        conversationMessages: [
          {'role': 'user', 'content': 'hello'},
          {'role': 'assistant', 'content': 'hi'},
        ],
      );
      expect(summary, contains('Chemistry'));
      final stored = ltm.getSessionSummary('stu-2', 'sess-9');
      expect(stored, contains('Chemistry'));
      final profile = await ltm.getStructuredProfile('stu-2');
      expect(profile.isSuccess, isTrue);
      expect(profile.data, isNotNull);
      expect(profile.data!.fatigueLevel, 'medium');
    });

    test('updateStudentProfileFromSummary merges workload + fatigue', () async {
      final profileRepo = _FakeProfileRepo();
      final service = StudentProfileService(repository: profileRepo);
      final ltm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FakePendingRepo(),
        profileService: service,
      );
      await ltm.init();

      final result = await ltm.updateStudentProfileFromSummary(
        studentId: 'stu-3',
        summary: 'I can only study 90 minutes per day max. Fatigue level is high.',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.workloadLimitMinutesPerDay, 90);
      expect(result.data!.fatigueLevel, 'high');
    });

    LongTermMemory ltmWith(StudentProfileService service) {
      return LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FakePendingRepo(),
        profileService: service,
      );
    }

    test('init logs and completes when profile service init throws (behavioral)',
        () async {
      final service = _ControllableProfileService()..initThrows = true;
      final ltm = ltmWith(service);
      await expectLater(ltm.init(), completes);
    });

    test('storeSessionSummary still stores summary when profile evolve fails (behavioral)',
        () async {
      final service = _ControllableProfileService()..updateFails = true;
      final ltm = ltmWith(service);
      await ltm.init();

      await ltm.storeSessionSummary(
        'stu-fail',
        'sess-1',
        'My goal is to learn Chemistry in 60 days.',
      );

      expect(ltm.getSessionSummary('stu-fail', 'sess-1'), contains('Chemistry'));
      final profile = await ltm.getStructuredProfile('stu-fail');
      expect(profile.data, isNull);
    });

    test('storeSessionSummary still stores summary when profile evolve throws (behavioral)',
        () async {
      final service = _ControllableProfileService()..updateThrows = true;
      final ltm = ltmWith(service);
      await ltm.init();

      await ltm.storeSessionSummary(
        'stu-throw',
        'sess-1',
        'My goal is to learn Chemistry in 60 days.',
      );

      expect(ltm.getSessionSummary('stu-throw', 'sess-1'), contains('Chemistry'));
    });

    test('null profile service: update fails, reads return success null (behavioral)',
        () async {
      final ltm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FakePendingRepo(),
      );
      await ltm.init();

      final update = await ltm.updateStudentProfileFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Chemistry.',
      );
      expect(update.isFailure, isTrue);
      expect(update.error, contains('not wired'));

      final profile = await ltm.getStructuredProfile('stu-1');
      expect(profile.isSuccess, isTrue);
      expect(profile.data, isNull);

      final prompt = await ltm.getStructuredProfilePrompt('stu-1');
      expect(prompt.isSuccess, isTrue);
      expect(prompt.data, isNull);
    });

    test('updateStudentProfileFromSummary returns failure when service throws (behavioral)',
        () async {
      final service = _ControllableProfileService()..updateThrows = true;
      final ltm = ltmWith(service);
      await ltm.init();

      final result = await ltm.updateStudentProfileFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Chemistry.',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated profile update failure'));
    });

    test('getStructuredProfile returns failure when service throws (behavioral)',
        () async {
      final service = _ControllableProfileService()..getThrows = true;
      final ltm = ltmWith(service);
      await ltm.init();

      final result = await ltm.getStructuredProfile('stu-1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('simulated profile read failure'));
    });

    test('getStructuredProfilePrompt propagates profile read failure (behavioral)',
        () async {
      final service = _ControllableProfileService()..getFails = true;
      final ltm = ltmWith(service);
      await ltm.init();

      final prompt = await ltm.getStructuredProfilePrompt('stu-1');
      expect(prompt.isFailure, isTrue);
      expect(prompt.error, contains('simulated profile read failure'));
    });

    test('clearStudentMemory logs and completes when profile clear fails (behavioral)',
        () async {
      final service = _ControllableProfileService()..clearFails = true;
      final ltm = ltmWith(service);
      await ltm.init();

      await expectLater(ltm.clearStudentMemory('stu-1'), completes);
    });

    test('clearStudentMemory logs and completes when profile clear throws (behavioral)',
        () async {
      final service = _ControllableProfileService()..clearThrows = true;
      final ltm = ltmWith(service);
      await ltm.init();

      await expectLater(ltm.clearStudentMemory('stu-1'), completes);
    });
  });
}
