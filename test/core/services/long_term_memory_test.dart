import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';

class _FakeAgentMemoryStore extends AgentMemoryStore {
  final Map<String, String> _store = {};
  final Map<String, Map<String, dynamic>> _profiles = {};
  final Map<String, List<String>> _sessionLists = {};
  final Map<String, String> _sessionSummaries = {};

  @override
  Future<void> init() async {}

  @override
  Future<Result<void>> rememberFact(String studentId, String key, String value) async {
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
    _sessionSummaries['agent_session_${studentId}_$sessionId'] = summary;
    final listKey = 'agent_sessions_$studentId';
    _sessionLists.putIfAbsent(listKey, () => []);
    if (!_sessionLists[listKey]!.contains(sessionId)) {
      _sessionLists[listKey]!.add(sessionId);
    }
    return Result.success(null);
  }

  @override
  String? getSessionSummary(String studentId, String sessionId) {
    return _sessionSummaries['agent_session_${studentId}_$sessionId'];
  }

  @override
  List<String> getSessionIds(String studentId) {
    return _sessionLists['agent_sessions_$studentId'] ?? [];
  }

  @override
  Future<Result<void>> storeStudentProfile(
      String studentId, Map<String, dynamic> profile) async {
    _profiles[studentId] = profile;
    return Result.success(null);
  }

  @override
  Map<String, dynamic>? getStudentProfile(String studentId) {
    return _profiles[studentId];
  }

  @override
  Future<Result<void>> clearStudentMemory(String studentId) async {
    _store.removeWhere((k, _) => k.contains(studentId));
    _profiles.remove(studentId);
    _sessionLists.remove('agent_sessions_$studentId');
    _sessionSummaries.removeWhere((k, _) => k.contains(studentId));
    return Result.success(null);
  }
}

class _ReadyFakeAgentMemoryStore extends _FakeAgentMemoryStore {
  @override
  bool get isInitialized => true;
}

/// Hand-written fake [LlmService] that counts [chat] calls and returns a
/// fixed summary, proving generateAndStoreSummary spends no tokens when the
/// store cannot persist (no Hive I/O).
class _FakeLlmService extends LlmService {
  int chatCalls = 0;

  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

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
    chatCalls++;
    return Result.success('generated summary');
  }
}

/// Mimics Hive `put(key, item)` semantics: storing under an existing id
/// overwrites the previous value, so id collisions lose items.
class _HiveLikePendingActionRepository extends PendingActionRepository {
  final Map<String, PendingActionModel> storage = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(PendingActionModel action) async {
    storage[action.id] = action;
    return Result.success(null);
  }

  @override
  Future<Result<List<PendingActionModel>>> getPending(
      String studentId) async {
    return Result.success(
      storage.values
          .where((a) => a.studentId == studentId && a.status == 'pending')
          .toList(),
    );
  }
}

class _FakePendingActionRepository extends PendingActionRepository {
  final List<PendingActionModel> _actions = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(PendingActionModel action) async {
    _actions.add(action);
    return Result.success(null);
  }

  @override
  Future<Result<List<PendingActionModel>>> getPending(
      String studentId) async {
    return Result.success(
      _actions
          .where((a) => a.studentId == studentId && a.status == 'pending')
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }
}

void main() {
  late _FakeAgentMemoryStore fakeStore;
  late _FakePendingActionRepository fakeRepo;
  late LongTermMemory ltm;

  setUp(() {
    fakeStore = _ReadyFakeAgentMemoryStore();
    fakeRepo = _FakePendingActionRepository();
    ltm = LongTermMemory(
      store: fakeStore,
      pendingActionRepo: fakeRepo,
    );
  });

  group('LongTermMemory - Facts', () {
    test('rememberFact stores and recallFact retrieves', () async {
      await ltm.rememberFact('student1', 'preferredDifficulty', 'hard');
      expect(ltm.recallFact('student1', 'preferredDifficulty').data, equals('hard'));
    });

    test('recallFact returns null for missing key', () {
      expect(ltm.recallFact('student1', 'nonexistent').data, isNull);
    });

    test('facts are scoped by studentId', () async {
      await ltm.rememberFact('student1', 'preferredStyle', 'visual');
      await ltm.rememberFact('student2', 'preferredStyle', 'auditory');
      expect(ltm.recallFact('student1', 'preferredStyle').data, equals('visual'));
      expect(ltm.recallFact('student2', 'preferredStyle').data, equals('auditory'));
    });
  });

  group('LongTermMemory - Student Profile', () {
    test('storeStudentProfile and getStudentProfile', () async {
      await ltm.storeStudentProfile('student1', {
        'preferredDifficulty': 'medium',
        'teachingStyle': 'conversational',
      });
      final profile = ltm.getStudentProfile('student1');
      expect(profile, isNotNull);
      expect(profile!['preferredDifficulty'], equals('medium'));
      expect(profile['teachingStyle'], equals('conversational'));
    });

    test('storeStudentProfile merges with existing', () async {
      await ltm.storeStudentProfile('student1', {'preferredDifficulty': 'easy'});
      await ltm.storeStudentProfile('student1', {'teachingStyle': 'visual'});
      final profile = ltm.getStudentProfile('student1');
      expect(profile!['preferredDifficulty'], equals('easy'));
      expect(profile['teachingStyle'], equals('visual'));
    });

    test('getStudentProfile returns null for unknown student', () {
      expect(ltm.getStudentProfile('nonexistent'), isNull);
    });
  });

  group('LongTermMemory - Session Summaries', () {
    test('storeSessionSummary and getSessionSummary', () async {
      await ltm.storeSessionSummary('student1', 'session1', 'Great session');
      final summary = ltm.getSessionSummary('student1', 'session1');
      expect(summary, equals('Great session'));
    });

    test('getSessionSummary returns null for missing session', () {
      expect(ltm.getSessionSummary('student1', 'nonexistent'), isNull);
    });
  });

  group('LongTermMemory - Action Items', () {
    test('addActionItem creates pending action', () async {
      await ltm.addActionItem('student1', 'review',
          topicTitle: 'Stoichiometry');
      final items = await ltm.getPendingActionItems('student1');
      expect(items.isSuccess, isTrue);
      expect(items.data, hasLength(1));
      expect(items.data!.first.actionType, equals('review'));
      expect(items.data!.first.topicTitle, equals('Stoichiometry'));
    });

    test('getPendingActionItems returns empty list when none', () async {
      final items = await ltm.getPendingActionItems('student1');
      expect(items.isSuccess, isTrue);
      expect(items.data, isEmpty);
    });

    test('back-to-back action items in the same millisecond both persist (#1042)',
        () async {
      final hiveLikeRepo = _HiveLikePendingActionRepository();
      final hiveLtm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: hiveLikeRepo,
      );
      // Rapid burst: these run within the same millisecond window where
      // the old `ltm_<ms>_<studentId>` id collided and Hive `put`
      // overwrote earlier items.
      await hiveLtm.addActionItem('student1', 'review', topicTitle: 'One');
      await hiveLtm.addActionItem('student1', 'review', topicTitle: 'Two');
      await hiveLtm.addActionItem('student1', 'review', topicTitle: 'Three');

      expect(hiveLikeRepo.storage.keys.toSet(), hasLength(3),
          reason: 'every action item must get a unique id');
      for (final id in hiveLikeRepo.storage.keys) {
        expect(id, startsWith('ltm_'));
        expect(id, contains('_student1_'));
      }
      final items = await hiveLtm.getPendingActionItems('student1');
      expect(items.data, hasLength(3));
    });

    test('getPendingActionItems only returns pending items', () async {
      await ltm.addActionItem('student1', 'schedule');
      await ltm.addActionItem('student2', 'review', topicTitle: 'Algebra');
      final items = await ltm.getPendingActionItems('student1');
      expect(items.isSuccess, isTrue);
      expect(items.data, hasLength(1));
      expect(items.data!.first.actionType, equals('schedule'));
    });
  });

  group('LongTermMemory - Memory Context', () {
    test('buildMemoryContext includes profile when available', () async {
      await ltm.storeStudentProfile('student1', {
        'preferredDifficulty': 'hard',
        'teachingStyle': 'visual',
      });
      final context = await ltm.buildMemoryContext('student1');
      expect(context, contains('Student Profile:'));
      expect(context, contains('preferredDifficulty'));
      expect(context, contains('visual'));
    });

    test('buildMemoryContext includes recent summaries', () async {
      await ltm.storeSessionSummary(
          'student1', 's1', 'Covered algebra basics');
      final context = await ltm.buildMemoryContext('student1');
      expect(context, contains('Session Summaries'));
      expect(context, contains('Covered algebra basics'));
    });

    test('buildMemoryContext includes pending action items', () async {
      await ltm.addActionItem('student1', 'review',
          topicTitle: 'Physics review');
      final context = await ltm.buildMemoryContext('student1');
      expect(context, contains('Pending Action Items'));
      expect(context, contains('Physics review'));
    });

    test('buildMemoryContext returns sections with empty data', () async {
      final context = await ltm.buildMemoryContext('student1');
      expect(context, isNotEmpty);
      expect(context, contains('LONG-TERM MEMORY CONTEXT'));
    });
  });

  group('LongTermMemory - getRecentStudentSummaries', () {
    test('returns recent summaries in reverse order', () async {
      await ltm.storeSessionSummary('student1', 's1', 'First session');
      await ltm.storeSessionSummary('student1', 's2', 'Second session');
      final summaries = await ltm.getRecentStudentSummaries('student1');
      expect(summaries, hasLength(2));
      expect(summaries.first, equals('Second session'));
      expect(summaries.last, equals('First session'));
    });

    test('respects limit parameter', () async {
      for (var i = 1; i <= 10; i++) {
        await ltm.storeSessionSummary('student1', 's$i', 'Session $i');
      }
      final summaries = await ltm.getRecentStudentSummaries('student1', limit: 3);
      expect(summaries, hasLength(3));
      expect(summaries.first, equals('Session 10'));
    });

    test('returns empty list for unknown student', () async {
      final summaries = await ltm.getRecentStudentSummaries('nonexistent');
      expect(summaries, isEmpty);
    });
  });

  group('LongTermMemory - clearStudentMemory', () {
    test('clears all data for a student', () async {
      await ltm.rememberFact('student1', 'key', 'value');
      await ltm.storeSessionSummary('student1', 's1', 'summary');
      await ltm.storeStudentProfile('student1', {'key': 'val'});
      await ltm.addActionItem('student1', 'review');

      await ltm.clearStudentMemory('student1');

      expect(ltm.recallFact('student1', 'key').data, isNull);
      expect(ltm.getSessionSummary('student1', 's1'), isNull);
      expect(ltm.getStudentProfile('student1'), isNull);
      final items = await ltm.getPendingActionItems('student1');
      expect(items.isSuccess, isTrue);
      expect(items.data, hasLength(1));
    });
  });

  group('LongTermMemory - init', () {
    test('init initializes dependencies', () async {
      final freshLtm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FakePendingActionRepository(),
      );
      await expectLater(freshLtm.init(), completes);
    });
  });

  group('LongTermMemory - generateAndStoreSummary init guard', () {
    test('returns failure without calling the LLM when the store is not initialized', () async {
      // Reproduces issue #384: the summary must fail (empty) instead of
      // spending LLM tokens on text that would be silently discarded.
      final fakeLlm = _FakeLlmService();
      final uninitLtm = LongTermMemory(
        store: AgentMemoryStore(),
        pendingActionRepo: _FakePendingActionRepository(),
      );
      final summary = await uninitLtm.generateAndStoreSummary(
        llmService: fakeLlm,
        modelId: 'test-model',
        studentId: 'student1',
        sessionId: 's1',
        conversationMessages: const [],
      );
      expect(summary.isFailure, isTrue);
      expect(summary.error, contains('not initialized'));
      expect(fakeLlm.chatCalls, 0,
          reason: 'no tokens spent when the store cannot persist');
    });

    test('persists the summary when the store is initialized', () async {
      final fakeLlm = _FakeLlmService();
      final readyStore = _ReadyFakeAgentMemoryStore();
      final readyLtm = LongTermMemory(
        store: readyStore,
        pendingActionRepo: _FakePendingActionRepository(),
      );
      final summary = await readyLtm.generateAndStoreSummary(
        llmService: fakeLlm,
        modelId: 'test-model',
        studentId: 'student1',
        sessionId: 's1',
        conversationMessages: const [],
      );
      expect(summary.isSuccess, isTrue);
      expect(summary.data, 'generated summary');
      expect(fakeLlm.chatCalls, 1);
      expect(
        readyLtm.getSessionSummary('student1', 's1'),
        'generated summary',
        reason: 'tutor lesson summary persists once the store is initialized',
      );
    });
  });

  group('LongTermMemory - failure propagation', () {
    test('addActionItem propagates create Result.failure', () async {
      final failCreateLtm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FailingCreatePendingActionRepository(),
      );
      final result = await failCreateLtm.addActionItem('student1', 'review');
      expect(result.isFailure, isTrue);
      expect(result.error, equals('pending action create failed'));
    });

    test('getPendingActionItems propagates inner Result.failure', () async {
      final failingRepo = _FailingPendingActionRepository();
      final ltmFail = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: failingRepo,
      );
      final result = await ltmFail.getPendingActionItems('student1');
      expect(result.isFailure, isTrue);
    });

    test('getPendingActionItems succeeds with empty list when inner succeeds empty', () async {
      final emptyLtm = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: _FakePendingActionRepository(),
      );
      final result = await emptyLtm.getPendingActionItems('unknown');
      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });

    test('buildMemoryContext gracefully handles pending failure and still returns context', () async {
      final failingRepo = _FailingPendingActionRepository();
      final ltmFail = LongTermMemory(
        store: _FakeAgentMemoryStore(),
        pendingActionRepo: failingRepo,
      );
      final context = await ltmFail.buildMemoryContext('student1');
      expect(context, contains('LONG-TERM MEMORY CONTEXT'));
    });
  });

  group('LongTermMemory - generateAndStoreSummary Result contract', () {
    test('returns success and persists summary on LLM success', () async {
      final fakeLlm = _FakeSummaryLlmService(
        result: Result.success('Session covered algebra basics'),
      );
      final result = await ltm.generateAndStoreSummary(
        llmService: fakeLlm,
        modelId: 'test-model',
        studentId: 'student1',
        sessionId: 's1',
        conversationMessages: [
          {'role': 'user', 'content': 'Hello'},
          {'role': 'assistant', 'content': 'Hi there'},
        ],
        topicTitle: 'Algebra',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, equals('Session covered algebra basics'));
      // Behavioral: summary is retrievable from the store.
      expect(ltm.getSessionSummary('student1', 's1'),
          equals('Session covered algebra basics'));
    });

    test('returns failure instead of empty string on LLM failure', () async {
      final fakeLlm = _FakeSummaryLlmService(
        result: Result.failure('LLM unavailable'),
      );
      final result = await ltm.generateAndStoreSummary(
        llmService: fakeLlm,
        modelId: 'test-model',
        studentId: 'student1',
        sessionId: 's-fail',
        conversationMessages: [
          {'role': 'user', 'content': 'Hello'},
          {'role': 'assistant', 'content': 'Hi'},
        ],
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('LLM unavailable'));
      // No empty-string sentinel is persisted.
      expect(ltm.getSessionSummary('student1', 's-fail'), isNull);
    });

    test('returns failure when store throws', () async {
      final fakeLlm = _FakeSummaryLlmService(
        result: Result.success('Summary text'),
      );
      final throwingLtm = LongTermMemory(
        store: _ThrowingSummaryStore(),
        pendingActionRepo: _FakePendingActionRepository(),
      );
      final result = await throwingLtm.generateAndStoreSummary(
        llmService: fakeLlm,
        modelId: 'test-model',
        studentId: 'student1',
        sessionId: 's-throw',
        conversationMessages: [
          {'role': 'user', 'content': 'Hi'},
          {'role': 'assistant', 'content': 'Hello'},
        ],
      );
      expect(result.isFailure, isTrue);
    });

    test('returns failure when store returns Result.failure', () async {
      final fakeLlm = _FakeSummaryLlmService(
        result: Result.success('Summary text'),
      );
      final failingLtm = LongTermMemory(
        store: _ResultFailingSummaryStore(),
        pendingActionRepo: _FakePendingActionRepository(),
      );
      final result = await failingLtm.generateAndStoreSummary(
        llmService: fakeLlm,
        modelId: 'test-model',
        studentId: 'student1',
        sessionId: 's-fail-store',
        conversationMessages: [
          {'role': 'user', 'content': 'Hi'},
          {'role': 'assistant', 'content': 'Hello'},
        ],
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('store rejected'));
    });
  });
}

class _FailingCreatePendingActionRepository extends PendingActionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(PendingActionModel action) async {
    return Result.failure('pending action create failed');
  }

  @override
  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    return Result.success(<PendingActionModel>[]);
  }
}

class _FailingPendingActionRepository extends PendingActionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    return Result.failure('pending fetch failed');
  }
}

class _FakeSummaryLlmService extends LlmService {
  final Result<String> stubResult;

  _FakeSummaryLlmService({required Result<String> result})
      : stubResult = result,
        super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
          ),
        );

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
  }) async => stubResult;
}

class _ThrowingSummaryStore extends AgentMemoryStore {
  @override
  bool get isInitialized => true;

  @override
  Future<void> init() async {}

  @override
  Future<Result<void>> rememberFact(
      String studentId, String key, String value) async =>
      Result.success(null);

  @override
  String? recallFact(String studentId, String key) => null;

  @override
  Future<Result<void>> storeSessionSummary(
      String studentId, String sessionId, String summary) async {
    throw Exception('store failed');
  }

  @override
  String? getSessionSummary(String studentId, String sessionId) => null;

  @override
  List<String> getSessionIds(String studentId) => const [];

  @override
  Future<Result<void>> storeStudentProfile(
      String studentId, Map<String, dynamic> profile) async =>
      Result.success(null);

  @override
  Map<String, dynamic>? getStudentProfile(String studentId) => null;

  @override
  Future<Result<void>> clearStudentMemory(String studentId) async =>
      Result.success(null);
}

class _ResultFailingSummaryStore extends _ThrowingSummaryStore {
  @override
  Future<Result<void>> storeSessionSummary(
      String studentId, String sessionId, String summary) async {
    return Result.failure('store rejected');
  }
}
