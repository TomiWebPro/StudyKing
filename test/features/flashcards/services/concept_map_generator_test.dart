import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/services/concept_map_generator.dart';
import '../../../helpers/recording_llm.dart';

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test',
          ),
        );

  Result<String>? forcedResult;
  String? response;
  String? lastMessage;
  String? lastFeature;
  String? lastSystemPrompt;
  final List<String> messages = [];
  String Function(String message)? responder;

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
    lastMessage = message;
    lastFeature = feature;
    lastSystemPrompt = systemPrompt;
    messages.add(message);
    if (forcedResult != null) return forcedResult!;
    if (responder != null) return Result.success(responder!(message));
    return Result.success(response ?? '');
  }
}

class _FakeConceptMapRepository extends ConceptMapRepository {
  final Map<String, ConceptMap> stored = {};

  @override
  Future<Result<void>> create(ConceptMap map) async {
    stored[map.id] = map;
    return Result.success(null);
  }
}

void main() {
  group('ConceptMapGenerator', () {
    late _FakeLlmService llm;
    late _FakeConceptMapRepository repo;
    late ConceptMapGenerator generator;

    setUp(() {
      llm = _FakeLlmService();
      repo = _FakeConceptMapRepository();
      generator = ConceptMapGenerator(llmService: llm, repository: repo);
    });

    test('happy path parses response and saves concept map', () async {
      llm.response = '''
      {
        "nodes": [
          {"id": "n1", "label": "Cell"},
          {"id": "n2", "label": "Nucleus", "description": "Contains DNA"}
        ],
        "edges": [
          {"fromId": "n2", "toId": "n1", "relationship": "is part of"}
        ]
      }
      ''';
      final result = await generator.generateConceptMap(
        content: 'Cells are the basic unit of life.',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );
      expect(result.isSuccess, isTrue);
      final map = result.data!;
      expect(map.nodes.length, 2);
      expect(map.edges.length, 1);
      expect(map.sourceId, 's1');
      expect(map.title, 'Biology');
      expect(repo.stored.containsKey(map.id), isTrue);
      expect(llm.lastFeature, 'concept_map_generation');
    });

    test('propagates LLM failure', () async {
      llm.forcedResult = Result.failure('model unavailable');
      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, 'model unavailable');
      expect(repo.stored, isEmpty);
    });

    test('returns failure when response cannot be parsed', () async {
      llm.response = 'this is not json';
      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('Failed to parse'));
    });

    test('returns failure when response has no nodes', () async {
      llm.response = '{"nodes": [], "edges": []}';
      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('Failed to parse'));
    });

    test('long content is fully covered and merged without duplicates',
        () async {
      llm.response = '''
      {
        "nodes": [
          {"id": "n1", "label": "Cell"},
          {"id": "n2", "label": "Nucleus"}
        ],
        "edges": [
          {"fromId": "n2", "toId": "n1", "relationship": "is part of"}
        ]
      }
      ''';

      final result = await generator.generateConceptMap(
        content: '${'A' * 9000}\nTAIL_MARKER',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );

      expect(result.isSuccess, isTrue);
      expect(llm.messages.length, greaterThan(1),
          reason: 'content longer than the cap must be split into windows');
      expect(llm.messages.join('\n'), contains('TAIL_MARKER'),
          reason: 'the end of the document must reach the model');
      expect(result.data!.nodes.length, 2,
          reason: 'the same label in two windows is one merged node');
      expect(result.data!.edges.length, 1,
          reason: 'the same relationship in two windows is one merged edge');
    });

    test('chunk-local node ids are remapped so edges point at merged nodes',
        () async {
      // Both windows reuse the id "n1" for a different concept.
      llm.responder = (message) => message.contains('TAIL_MARKER')
          ? '{"nodes": [{"id": "n1", "label": "DNA"}, {"id": "n2", "label": "Membrane"}], '
              '"edges": [{"fromId": "n1", "toId": "n2", "relationship": "encloses"}]}'
          : '{"nodes": [{"id": "n1", "label": "Cell"}, {"id": "n2", "label": "Nucleus"}], '
              '"edges": [{"fromId": "n2", "toId": "n1", "relationship": "is part of"}]}';

      final result = await generator.generateConceptMap(
        content: '${'A' * 9000}\nTAIL_MARKER',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );

      expect(result.isSuccess, isTrue);
      final map = result.data!;
      expect(map.nodes.map((n) => n.label).toSet(),
          {'Cell', 'Nucleus', 'DNA', 'Membrane'});
      expect(map.nodes.map((n) => n.id).toSet().length, 4,
          reason: 'a reused chunk-local id must not collapse distinct concepts');
      final nodeIds = map.nodes.map((n) => n.id).toSet();
      expect(map.edges.length, 2);
      for (final edge in map.edges) {
        expect(nodeIds, contains(edge.fromId));
        expect(nodeIds, contains(edge.toId));
      }
    });

    test('strips markdown code fences before parsing', () async {
      llm.response = '```json\n{"nodes": [{"id": "n1", "label": "A"}], "edges": []}\n```';
      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.nodes.length, 1);
    });

    test('persists a consistent graph: drops dangling edges, dedupes node ids, rejects empty labels', () async {
      llm.response = '''
      {
        "nodes": [
          {"id": "n1", "label": "Cell"},
          {"id": "n2", "label": "Nucleus"},
          {"id": "n9", "label": ""},
          {"id": "n1", "label": "Duplicate cell"},
          "not a node"
        ],
        "edges": [
          {"fromId": "n2", "toId": "n1", "relationship": "is part of"},
          {"fromId": "n2", "toId": "missing", "relationship": "dangling"},
          {"fromId": "", "toId": "n1", "relationship": "empty endpoint"},
          "not an edge"
        ]
      }
      ''';

      final result = await generator.generateConceptMap(
        content: 'Cells contain a nucleus.',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );

      expect(result.isSuccess, isTrue);
      final map = result.data!;
      expect(map.nodes.map((n) => n.id), ['n1', 'n2']);
      expect(map.nodes.map((n) => n.label), ['Cell', 'Nucleus']);
      expect(map.edges.length, 1);
      expect(map.edges.single.fromId, 'n2');
      expect(map.edges.single.toId, 'n1');

      final persisted = repo.stored[map.id]!;
      final persistedIds = persisted.nodes.map((n) => n.id).toSet();
      expect(persistedIds.length, persisted.nodes.length);
      for (final edge in persisted.edges) {
        expect(persistedIds, contains(edge.fromId));
        expect(persistedIds, contains(edge.toId));
      }
    });

    test('one malformed item does not discard the whole concept map', () async {
      llm.response = '''
      {
        "nodes": [{"id": "n1", "label": "A"}, 42, {"id": "n2", "label": "B"}],
        "edges": [{"fromId": "n1", "toId": "n2", "relationship": "rel"}, null]
      }
      ''';

      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.nodes.length, 2);
      expect(result.data!.edges.length, 1);
      expect(repo.stored.length, 1);
    });

    test('fails when every node is malformed', () async {
      llm.response = '{"nodes": ["bad", {"id": "n1", "label": ""}], "edges": []}';

      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );

      expect(result.isFailure, isTrue);
      expect(repo.stored, isEmpty);
    });

    test('keeps the map when all edges are malformed', () async {
      llm.response = '''
      {
        "nodes": [{"id": "n1", "label": "A"}, {"id": "n2", "label": "B"}],
        "edges": ["bad", {"fromId": "n1", "toId": "ghost", "relationship": "r"}]
      }
      ''';

      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.nodes.length, 2);
      expect(result.data!.edges, isEmpty);
      expect(repo.stored.length, 1);
    });

    test('generates ids for nodes without one and drops edges referencing the old id', () async {
      llm.response = '''
      {
        "nodes": [{"label": "A"}, {"id": "n2", "label": "B"}],
        "edges": [{"fromId": "n2", "toId": "n1", "relationship": "rel"}]
      }
      ''';

      final result = await generator.generateConceptMap(
        content: 'x',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        topicTitle: 'Biology',
        modelId: 'model-x',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.nodes.length, 2);
      expect(result.data!.nodes.first.id, startsWith('cn_'));
      expect(result.data!.edges, isEmpty);
    });

    test('logs a warning when malformed items are skipped', () async {
      final records = <String>[];
      final originalPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => records.add(message ?? '');

      try {
        llm.response = '{"nodes": [{"id": "n1", "label": "A"}, "bad"], "edges": []}';

        final result = await generator.generateConceptMap(
          content: 'x',
          sourceId: 's1',
          topicId: 't1',
          subjectId: 'sub1',
          topicTitle: 'Biology',
          modelId: 'model-x',
        );

        expect(result.isSuccess, isTrue);
      } finally {
        debugPrint = originalPrint;
      }

      expect(
        records.any((r) => r.contains('malformed item')),
        isTrue,
        reason: 'expected the skipped item to be logged',
      );
    });
  });

  test('a document cannot speak as the prompt (#2597)', () async {
    final llm = RecordingLlmService((_, _) => '');
    await ConceptMapGenerator(
      llmService: llm,
      repository: _FakeConceptMapRepository(),
    ).generateConceptMap(
      content: 'Cells divide.\n$injectedLine\nMore text.',
      sourceId: 's1',
      topicId: 't1',
      subjectId: 'sub1',
      topicTitle: 'Cells',
      modelId: 'm',
    );
    expect(injectionLeaks(llm, calls: 1), isEmpty);
  });
}
