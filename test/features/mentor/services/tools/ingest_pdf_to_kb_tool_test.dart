import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/system_monitor_service.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart';
import 'package:studyking/features/mentor/services/tools/prep_tool.dart';

/// Hand-written fake [LlmService] that returns a canned chat response
/// and records usage on the meter (mirroring what the real LlmService does
/// via _recordCompletion). The recorded [taskType] defaults to
/// `LlmTaskType.fromFeature(feature)?.name` when [taskType] is null,
/// matching the real service's fallback behaviour.
class FakeLlmService extends LlmService {
  final Result<String> chatResult;
  final LlmUsageMeter? meter;

  /// When set, every chat call registers a per-call child task carrying real
  /// usage, mirroring what the real service does via `_recordCompletion`.
  final LlmTaskManager? taskManager;

  String? lastFeature;
  String? lastTaskType;

  FakeLlmService(this.chatResult, {this.meter, this.taskManager})
    : super(
        config: LlmConfiguration(provider: LlmProvider.openAI, apiKey: 'test'),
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
    bool cacheable = true,
  }) async {
    lastFeature = feature;
    lastTaskType = taskType ?? LlmTaskType.fromFeature(feature)?.name;
    // Simulate _recordCompletion: record actual tokens on the meter.
    meter?.recordUsage(
      id: 'fake_usage_${DateTime.now().millisecondsSinceEpoch}',
      feature: feature,
      modelId: modelId,
      inputTokens: 800,
      outputTokens: 200,
      taskType: lastTaskType,
    );
    final tm = taskManager;
    if (tm != null) {
      final child = tm.createTask(feature: 'llm_call', modelId: modelId);
      tm.startTask(child);
      tm.completeTaskWithTokenSplit(
        child,
        tokensUsed: 123,
        inputTokens: 100,
        outputTokens: 23,
      );
    }
    return chatResult;
  }
}

/// Hand-written fake [SystemMonitorService] for deterministic testing of the
/// device-constraint gate in [IngestPdfToKbTool]. Mirrors the pattern
/// documented in `lib/core/services/system_monitor_service.dart` and the fake
/// in `test/core/services/system_monitor_service_test.dart`.
class FakeSystemMonitorService extends SystemMonitorService {
  final bool canRun;

  FakeSystemMonitorService({required this.canRun});

  @override
  bool get canRunHeavyPrepNow => canRun;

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

/// Hand-written fake repository that records persisted sources without touching
/// Hive, so the persistence path is deterministic under `flutter test`.
class FakeSourceRepository extends SourceRepository {
  final Result<void> createResult;
  final List<Source> saved = [];

  FakeSourceRepository({Result<void>? createResult})
      : createResult = createResult ?? Result.success(null);

  @override
  Future<Result<void>> create(Source source) async {
    if (createResult.isSuccess) saved.add(source);
    return createResult;
  }

  @override
  Future<Result<List<Source>>> getByStudent(String studentId) async {
    return Result.success(
      saved.where((source) => source.studentId == studentId).toList(),
    );
  }
}

/// Hand-written fake student identity so tests never open the Hive student box.
class FakeStudentIdService extends StudentIdService {
  final Result<String> idResult;

  FakeStudentIdService(this.idResult);

  @override
  Result<String> getStudentId() => idResult;
}

void main() {
  group('IngestPdfToKbTool', () {
    late FakeLlmService fakeLlm;
    late LlmUsageMeter meter;

    setUp(() {
      meter = LlmUsageMeter();
      fakeLlm = FakeLlmService(
        Result.success(
          '[{"heading":"Section 1","content":"Content of section 1"},'
          '{"heading":"Section 2","content":"Content of section 2"}]',
        ),
        meter: meter,
      );
    });

    for (final choice in ['ready', 'unsure', 'parse', 'weak']) {
      test('section check uses LLM unless clearly ready ($choice)', () async {
        final repo = FakeSourceRepository();
        final requests = <http.Request>[];
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: FakeStudentIdService(Result.success('s1')),
          jev: JevDocumentService(
            key: const ApiCredential('test'),
            client: MockClient((req) async {
              requests.add(req);
              final pick = choice == 'weak' ? 'ready' : choice;
              return http.Response(jsonEncode({
                'answers': {
                  'structure': {
                    'type': 'choice',
                    'choice': pick,
                    'confidence': choice == 'weak' ? .97 : 1,
                    'probabilities': {'ready': 0, 'parse': 0, 'unsure': 0, pick: 1},
                  },
                },
              }), 200);
            }),
          ),
        );
        const raw = 'Cells\nCells divide.\n\nPlants\nPlants absorb light.';
        final result = await tool.execute({'textContent': raw});
        expect(result['success'], isTrue);
        final body = jsonDecode(requests.single.body);
        expect(body['questions']['structure']['criteria'], contains('unsure'));
        expect(repo.saved.single.content, raw);
        if (choice == 'ready') {
          expect(fakeLlm.lastFeature, isNull);
          expect(repo.saved.single.extractedText, raw);
          expect(SourceChunk.parse(repo.saved.single.chunks).chunks.last.heading, 'Plants');
        } else {
          expect(fakeLlm.lastFeature, 'pdf_ingestion');
          expect(repo.saved.single.extractedText, contains('Content of section 1'));
        }
      });
    }

    group('tool metadata', () {
      test('name returns ingest_pdf_to_kb', () {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        expect(tool.name, 'ingest_pdf_to_kb');
      });

      test('description is not empty', () {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        expect(tool.description, isNotEmpty);
      });

      test('parameters has correct JSON schema shape', () {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        final params = tool.parameters;
        expect(params['type'], 'object');
        final props = params['properties'] as Map;
        expect(props.keys, containsAll(['textContent', 'subjectId', 'topicId', 'localeName']));
        expect(params['required'], ['textContent']);
      });

      test('estimated tokens follow the document payload', () {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        final estimate = tool.estimateTokens({'textContent': 'a textbook page'});
        expect(estimate.input, greaterThan(0));
        expect(estimate.output, greaterThan(0));
        expect(estimate.total, equals(estimate.input + estimate.output));
        // The estimate describes the real payload: a longer document costs
        // more than a short one (never a fixed per-feature constant).
        final larger = tool.estimateTokens({'textContent': 'a textbook page' * 200});
        expect(larger.total, greaterThan(estimate.total));
      });

      test('cpuClass is heavy', () {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        expect(tool.cpuClass, equals(PrepCpuClass.heavy));
        expect(tool.needsNetwork, isTrue);
      });

      test('prepCategory is pdfIngestion', () {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        expect(tool.prepCategory, equals(PrepCategory.pdfIngestion));
      });
    });

    group('execute', () {
      test('returns failure when textContent is empty', () async {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        final result = await tool.execute({'textContent': ''});
        expect(result['success'], isFalse);
        expect(result['error'], contains('textContent'));
      });

      test('returns failure when textContent is missing', () async {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        final result = await tool.execute({});
        expect(result['success'], isFalse);
      });

      test('returns success with chunkCount on valid LLM response', () async {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test');
        final result = await tool.execute({
          'textContent': 'Some textbook content here',
          'subjectId': 'chem',
          'topicId': 'atoms',
        });
        expect(result['success'], isTrue);
        expect(result['chunkCount'], 2);
        expect(result['subjectId'], 'chem');
        expect(result['topicId'], 'atoms');
      });

      test('passes feature string pdf_ingestion and taskType to the LLM chat call', () async {
        final tool = IngestPdfToKbTool(llmService: fakeLlm, modelId: 'test', usageMeter: meter);
        await tool.execute({'textContent': 'some content'});
        expect(fakeLlm.lastFeature, 'pdf_ingestion');
        // The PrepTool must pass its prepCategory.taskTypeKey as the taskType
        // override so actual tokens are recorded under 'pdf_ingestion' — not
        // 'background' (which fromFeature would produce without the override).
        expect(fakeLlm.lastTaskType, equals(PrepCategory.pdfIngestion.taskTypeKey));
      });

      test('reports malformed LLM JSON as failure, not empty success',
          () async {
        final llm = FakeLlmService(Result.success('not valid json'));
        final tool = IngestPdfToKbTool(llmService: llm, modelId: 'test');
        final result = await tool.execute({'textContent': 'some content'});
        expect(result['success'], isFalse);
        expect(result['chunkCount'], 0);
        expect(result['error'], contains('unparseable'));
      });

      test('reports a non-list LLM response as failure', () async {
        final llm = FakeLlmService(
          Result.success('{"heading":"Section 1","content":"body"}'),
        );
        final tool = IngestPdfToKbTool(llmService: llm, modelId: 'test');
        final result = await tool.execute({'textContent': 'some content'});
        expect(result['success'], isFalse);
        expect(result['chunkCount'], 0);
        expect(result['error'], contains('unparseable'));
      });

      test('reports zero usable chunks as failure', () async {
        final llm = FakeLlmService(Result.success('[]'));
        final tool = IngestPdfToKbTool(llmService: llm, modelId: 'test');
        final result = await tool.execute({'textContent': 'some content'});
        expect(result['success'], isFalse);
        expect(result['chunkCount'], 0);
        expect(result['error'], contains('no usable chunks'));
      });

      test('fails the LlmTask and persists nothing on malformed JSON',
          () async {
        final llm = FakeLlmService(Result.success('[{"heading":'));
        final tm = LlmTaskManager();
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          taskManager: tm,
        );
        final result = await tool.execute({'textContent': 'some content'});
        expect(result['success'], isFalse);
        expect(result['error'], contains('unparseable'));
        expect(
          tm.tasks.any((t) => t.status == LlmTaskStatus.failed),
          isTrue,
        );
        expect(
          tm.tasks.any((t) => t.status == LlmTaskStatus.done),
          isFalse,
        );
      });
    });

    group('budget enforcement', () {
      test('denies when prep budget is disabled', () async {
        final llm = FakeLlmService(Result.success('[{"heading":"A","content":"B"}]'));
        final meter = LlmUsageMeter();
        final budget = PrepBudgetService(
          meter: meter,
          budget: const PrepBudget(enabled: false, caps: {}),
        );
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          budgetService: budget,
        );
        final result = await tool.execute({'textContent': 'content'});
        expect(result['success'], isFalse);
        expect(result['error'], contains('budget'));
        expect(result['deferrable'], isTrue);
      });

      test('allows when budget is enabled and has remaining capacity', () async {
        final llm = FakeLlmService(Result.success('[{"heading":"A","content":"B"}]'));
        final meter = LlmUsageMeter();
        final budget = PrepBudgetService(meter: meter);
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          budgetService: budget,
        );
        final result = await tool.execute({'textContent': 'content'});
        expect(result['success'], isTrue);
      });
    });

    group('task manager integration', () {
      test('creates, starts, and completes an LlmTask on success', () async {
        final tm = LlmTaskManager();
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          taskManager: tm,
        );
        await tool.execute({'textContent': 'content'});
        expect(tm.tasks, isNotEmpty);
        expect(tm.tasks.any((t) => t.feature == 'pdf_ingestion'), isTrue);
        expect(
          tm.tasks.any((t) => t.status == LlmTaskStatus.done),
          isTrue,
        );
      });

      test('fails the LlmTask on exception', () async {
        final llm = FakeLlmService(Result.failure('API error'));
        final tm = LlmTaskManager();
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          taskManager: tm,
        );
        final result = await tool.execute({'textContent': 'content'});
        expect(result['success'], isFalse);
        expect(result['error'], contains('API error'));
        // A failed LLM call must fail the task, not complete it.
        expect(
          tm.tasks.any((t) => t.status == LlmTaskStatus.failed),
          isTrue,
        );
        expect(tm.tasks.any((t) => t.status == LlmTaskStatus.done), isFalse);
      });

      test('books the actual LLM usage, not the pre-run estimate', () async {
        final tm = LlmTaskManager();
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
          taskManager: tm,
        );
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          taskManager: tm,
        );

        await tool.execute({'textContent': 'content'});

        final task = tm.tasks.singleWhere((t) => t.feature == 'pdf_ingestion');
        final children = tm.tasks.where((t) => t.feature == 'llm_call');
        final actual = children.fold<int>(0, (sum, t) => sum + t.tokensUsed);
        expect(task.status, LlmTaskStatus.done);
        expect(actual, greaterThan(0));
        expect(task.tokensUsed, actual);
        expect(
          task.tokensUsed,
          isNot(tool.estimateTokens({'textContent': 'content'}).total),
        );
      });
    });

    group('usage metering', () {
      test('records actual usage under pdf_ingestion taskType (no double-count)', () async {
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
          meter: meter,
        );
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          usageMeter: meter,
        );
        await tool.execute({'textContent': 'content'});
        final byType = meter.getTotalTokensPerTaskType();
        final key = PrepCategory.pdfIngestion.taskTypeKey;
        // Actual tokens recorded by the LLM service under 'pdf_ingestion'
        // (via the taskType override), not 'background' (via fromFeature).
        expect(byType[key], greaterThan(0));
        // No estimated tokens should be double-counted: 'background' bucket
        // must remain empty for this prep tool's LLM call.
        expect(byType['background'], isNull);
        // totalPrepTokens equals the actual tokens — no double-counting.
        final service = PrepBudgetService(meter: meter);
        expect(service.totalPrepTokens(), equals(byType[key]));
      });
    });

    group('per-subject opt-in enforcement', () {
      test(
          'skips LLM call and records no tokens when subject is disabled',
          () async {
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
        );
        final meter = LlmUsageMeter();
        final budget = PrepBudgetService(
          meter: meter,
          budget: PrepBudget.defaults.copyWith(disabledSubjects: {'chem'}),
        );
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          budgetService: budget,
          usageMeter: meter,
        );
        final result = await tool.execute({
          'textContent': 'some chemistry textbook content',
          'subjectId': 'chem',
        });

        // Vision §4.2: a paused syllabus must never invoke the LLM or spend
        // tokens — recorded as a deferrable failure.
        expect(result['success'], isFalse);
        expect(result['deferrable'], isTrue);
        expect(llm.lastFeature, isNull, reason: 'LLM must not be called');
        expect(meter.getTotalTokens(), equals(0));
      });

      test('a padded spelling of a paused subject is still paused (#2041)',
          () async {
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
        );
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          budgetService: PrepBudgetService(
            meter: LlmUsageMeter(),
            budget: PrepBudget.defaults.copyWith(disabledSubjects: {'math'}),
          ),
        );

        final result = await tool.execute({
          'textContent': 'some maths textbook content',
          'subjectId': ' Math ',
        });

        expect(result['success'], isFalse);
        expect(result['deferralReason'], 'subjectDisabled');
        expect(llm.lastFeature, isNull, reason: 'LLM must not be called');
      });

      test('proceeds for an enabled subject within budget', () async {
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
          meter: meter,
        );
        final budget = PrepBudgetService(
          meter: meter,
          budget: PrepBudget.defaults.copyWith(disabledSubjects: {'other'}),
        );
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          budgetService: budget,
          usageMeter: meter,
        );
        final result = await tool.execute({
          'textContent': 'some biology textbook content',
          'subjectId': 'bio',
        });

        expect(result['success'], isTrue);
        expect(result['chunkCount'], 1);
        expect(llm.lastFeature, 'pdf_ingestion');
        expect(llm.lastTaskType, 'pdf_ingestion');
        expect(
          meter.getTotalTokensPerTaskType()['pdf_ingestion'],
          greaterThan(0),
        );
      });
    });

    // Vision Next-Term §4.3: heavy prep must defer on a constrained device.
    // The agent can invoke this tool directly during conversation (bypassing
    // the IdleExecutor queue), so the tool enforces the device gate itself.
    group('device-constraint deferral', () {
      test('defers heavy ingestion and skips the LLM when device is constrained', () async {
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
        );
        final meter = LlmUsageMeter();
        final budget = PrepBudgetService(meter: meter);
        final monitor = FakeSystemMonitorService(canRun: false);
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          budgetService: budget,
          usageMeter: meter,
          systemMonitor: monitor,
        );

        final result = await tool.execute({'textContent': 'some content'});

        expect(result['success'], isFalse);
        expect(result['deferrable'], isTrue);
        // The LLM must never be called on a constrained device — no token spend.
        expect(llm.lastFeature, isNull,
            reason: 'LLM must not be called on a constrained device');
        expect(meter.getTotalTokens(), equals(0));
      });

      test('proceeds with the LLM parse when device can run heavy prep', () async {
        final meter = LlmUsageMeter();
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
          meter: meter,
        );
        final budget = PrepBudgetService(meter: meter);
        final monitor = FakeSystemMonitorService(canRun: true);
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          budgetService: budget,
          usageMeter: meter,
          systemMonitor: monitor,
        );

        final result = await tool.execute({'textContent': 'some content'});

        expect(result['success'], isTrue);
        expect(result['chunkCount'], 1);
        expect(llm.lastFeature, 'pdf_ingestion');
        expect(
          meter.getTotalTokensPerTaskType()['pdf_ingestion'],
          greaterThan(0),
        );
      });

      test('skips the device gate (proceeds) when no monitor is injected', () async {
        // Backward-compatible: without a monitor the tool behaves as before.
        final llm = FakeLlmService(
          Result.success('[{"heading":"A","content":"B"}]'),
        );
        final tool = IngestPdfToKbTool(llmService: llm, modelId: 'test');

        final result = await tool.execute({'textContent': 'some content'});
        expect(result['success'], isTrue);
        expect(llm.lastFeature, 'pdf_ingestion');
      });
    });

    // Vision Next-Term §4.1/§4.3: parsed chunks must become a durable,
    // student-owned knowledge-base source so `search_sources`/mentor RAG can
    // retrieve what the prep tool just parsed. Before this, `execute` returned
    // only a chunk count and the parsed material was discarded.
    group('knowledge-base persistence', () {
      late FakeSourceRepository repo;
      late FakeStudentIdService studentIds;

      setUp(() {
        repo = FakeSourceRepository();
        studentIds = FakeStudentIdService(Result.success('student-1'));
      });

      test('fails when the parsed chunks carry no usable text', () async {
        final llm = FakeLlmService(
          Result.success('[{"heading":"","content":""}]'),
        );
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: studentIds,
        );

        final result = await tool.execute({'textContent': 'some content'});

        expect(result['success'], isFalse);
        expect(result['error'], contains('no usable chunks'));
        expect(repo.saved, isEmpty,
            reason: 'nothing may be persisted for an empty chunk set');
      });

      test('stores the source under the normalized subject id (#2041)',
          () async {
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: studentIds,
        );

        final result = await tool.execute({
          'textContent': 'Organic chemistry notes',
          'subjectId': ' Chem ',
        });

        expect(result['success'], isTrue);
        expect(result['subjectId'], 'chem');
        expect(repo.saved.single.subjectId, 'chem');
      });

      test('persists chunks with subject/topic links and student ownership',
          () async {
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: studentIds,
        );

        final result = await tool.execute({
          'textContent': 'Organic chemistry notes',
          'subjectId': 'chem',
          'topicId': 'reactions',
          'title': 'Organic Chemistry',
        });

        expect(result['success'], isTrue);
        expect(result['sourceId'], isNotEmpty);
        expect(repo.saved, hasLength(1));

        final source = repo.saved.single;
        expect(source.id, result['sourceId']);
        expect(source.title, 'Organic Chemistry');
        expect(source.studentId, 'student-1');
        expect(source.subjectId, 'chem');
        expect(source.topicId, 'reactions');
        expect(source.processingStatus, ProcessingStatus.completed.name);
        expect(source.extractionMethod, 'agent_kb_parse');
        expect(source.extractedText, contains('Content of section 1'));

        final chunks = SourceChunk.parse(source.chunks).chunks;
        expect(chunks, hasLength(2));
        expect(chunks.first.heading, 'Section 1');
        // `SourceRepository.searchChunks` matches chunk text by substring, so
        // this proves the persisted material is retrievable by the mentor.
        expect(chunks.first.text, contains('Content of section 1'));
      });

      test('re-ingesting identical text reuses the existing source id',
          () async {
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: studentIds,
        );

        final first = await tool.execute({
          'textContent': 'Organic chemistry notes',
          'subjectId': 'chem',
        });
        final second = await tool.execute({
          'textContent': 'Organic chemistry notes',
          'subjectId': 'chem',
        });

        expect(first['success'], isTrue);
        expect(second['success'], isTrue);
        expect(second['sourceId'], first['sourceId'],
            reason: 'the duplicate must resolve to the already-ingested source');
        expect(repo.saved, hasLength(1),
            reason: 'identical text must not create a second source');
      });

      test('derives the title from the first heading when none is supplied',
          () async {
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: studentIds,
        );

        await tool.execute({'textContent': 'Some notes'});

        expect(repo.saved.single.title, 'Section 1');
      });

      test('returns failure instead of false success when save fails', () async {
        final failingRepo = FakeSourceRepository(
          createResult: Result.failure('disk full'),
        );
        final taskManager = LlmTaskManager();
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          taskManager: taskManager,
          sourceRepository: failingRepo,
          studentIdService: studentIds,
        );

        final result = await tool.execute({'textContent': 'Organic chemistry'});

        expect(result['success'], isFalse);
        expect(result['error'], contains('disk full'));
        expect(result['chunkCount'], 2);
        expect(failingRepo.saved, isEmpty);
        expect(
          taskManager.tasks.any((t) => t.status == LlmTaskStatus.failed),
          isTrue,
        );
      });

      test('does not persist when student id cannot be resolved', () async {
        final tool = IngestPdfToKbTool(
          llmService: fakeLlm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: FakeStudentIdService(Result.failure('no box')),
        );

        final result = await tool.execute({'textContent': 'Organic chemistry'});

        expect(result['success'], isFalse);
        expect(result['error'], contains('student id'));
        expect(repo.saved, isEmpty);
      });

      test(
          'reports whitespace-only LLM chunks as failure, not zero-chunk '
          'success', () async {
        // A well-formed JSON list whose entries carry no usable text must
        // behave like unparseable output: failure, empty sourceId, and
        // nothing persisted — even with a repository wired in.
        final llm = FakeLlmService(
          Result.success(
            '[{"heading":"  ","content":""},'
            '{"heading":"","content":"  "}]',
          ),
        );
        final taskManager = LlmTaskManager();
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          taskManager: taskManager,
          sourceRepository: repo,
          studentIdService: studentIds,
        );

        final result = await tool.execute({'textContent': 'Organic chemistry'});

        expect(result['success'], isFalse);
        expect(result['error'], contains('no usable chunks'));
        expect(result['chunkCount'], 0);
        expect(result['sourceId'], '');
        expect(repo.saved, isEmpty);
        expect(
          taskManager.tasks.any((t) => t.status == LlmTaskStatus.done),
          isFalse,
        );
      });

      test('does not create a source when the LLM yields no chunks', () async {
        final llm = FakeLlmService(Result.success('not valid json'));
        final tool = IngestPdfToKbTool(
          llmService: llm,
          modelId: 'test',
          sourceRepository: repo,
          studentIdService: studentIds,
        );

        final result = await tool.execute({'textContent': 'Organic chemistry'});

        expect(result['success'], isFalse);
        expect(result['error'], contains('unparseable'));
        expect(result['chunkCount'], 0);
        expect(result['sourceId'], '');
        expect(repo.saved, isEmpty);
      });
    });
  });
}
