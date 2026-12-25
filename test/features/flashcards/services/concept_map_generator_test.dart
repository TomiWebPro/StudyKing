import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/services/concept_map_generator.dart';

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
    if (forcedResult != null) return forcedResult!;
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
}
