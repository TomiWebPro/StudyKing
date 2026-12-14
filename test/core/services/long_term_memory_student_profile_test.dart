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
  Future<void> init() async {}

  @override
  Future<void> rememberFact(String studentId, String key, String value) async {
    _store['agent_fact_${studentId}_$key'] = value;
  }

  @override
  String? recallFact(String studentId, String key) {
    return _store['agent_fact_${studentId}_$key'];
  }

  @override
  Future<void> storeSessionSummary(
      String studentId, String sessionId, String summary) async {
    _summaries['agent_session_${studentId}_$sessionId'] = summary;
    _lists.putIfAbsent('agent_sessions_$studentId', () => []);
    if (!_lists['agent_sessions_$studentId']!.contains(sessionId)) {
      _lists['agent_sessions_$studentId']!.add(sessionId);
    }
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
  });
}
