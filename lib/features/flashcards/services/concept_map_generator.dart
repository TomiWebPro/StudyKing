import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';

class ConceptMapGenerator {
  static final Logger _logger = const Logger('ConceptMapGenerator');
  final LlmService _llmService;
  final ConceptMapRepository _repository;

  ConceptMapGenerator({
    required LlmService llmService,
    required ConceptMapRepository repository,
  })  : _llmService = llmService,
        _repository = repository;

  Future<Result<ConceptMap>> generateConceptMap({
    required String content,
    required String sourceId,
    required String topicId,
    required String subjectId,
    required String topicTitle,
    required String modelId,
    String localeName = 'en',
  }) async {
    try {
      final prompt = _buildPrompt(content, topicTitle);
      final systemPrompt = _buildSystemPrompt(localeName);

      final result = await _llmService.chat(
        message: prompt,
        modelId: modelId,
        systemPrompt: systemPrompt,
        feature: 'concept_map_generation',
      );

      if (result.isFailure) {
        _logger.w('Concept map generation failed: ${result.error}');
        return Result.failure(result.error ?? 'Failed to generate the concept map');
      }

      final parsed = _parseConceptMap(
        result.data!,
        sourceId: sourceId,
        topicId: topicId,
        subjectId: subjectId,
        title: topicTitle,
      );

      if (parsed == null) {
        return Result.failure('Failed to parse concept map response');
      }

      final saveResult = await _repository.create(parsed);
      if (saveResult.isFailure) {
        _logger.w('Failed to save concept map: ${saveResult.error}');
        return Result.failure(saveResult.error ?? 'Failed to save the concept map');
      }

      _logger.d('Generated concept map with ${parsed.nodes.length} nodes and ${parsed.edges.length} edges');
      return Result.success(parsed);
    } catch (e) {
      _logger.w('Concept map generation failed', e);
      return Result.failure(e.toString());
    }
  }

  ConceptMap? _parseConceptMap(
    String response, {
    required String sourceId,
    required String topicId,
    required String subjectId,
    required String title,
  }) {
    final decoded = LlmJson.decodeObject(
      response,
      context: 'ConceptMapGenerator',
    );
    if (decoded.isFailure) {
      _logger.w('Failed to decode concept map response: ${decoded.error}');
      return null;
    }
    final map = decoded.data!;

    final nodes = _parseNodes(map['nodes']);
    if (nodes.isEmpty) {
      _logger.w('Concept map response has no valid nodes');
      return null;
    }

    final nodeIds = nodes.map((node) => node.id).toSet();
    final edges = _parseEdges(map['edges'], nodeIds: nodeIds);

    return ConceptMap(
      id: IdGenerator.generate('cm'),
      sourceId: sourceId,
      topicId: topicId,
      subjectId: subjectId,
      // Data-only title: presentation layers add their own localized label.
      title: title,
      nodes: nodes,
      edges: edges,
      createdAt: DateTime.now(),
    );
  }

  /// Parses the node list, skipping malformed items and collapsing duplicate
  /// ids so the persisted graph never has two nodes with the same id.
  List<ConceptNode> _parseNodes(Object? rawNodes) {
    if (rawNodes == null) return [];
    if (rawNodes is! List) {
      _logger.w(
        'ConceptMapGenerator: "nodes" was ${rawNodes.runtimeType}, expected a JSON array',
      );
      return [];
    }

    final parsed = LlmJson.mapItems<ConceptNode>(
      rawNodes,
      context: 'ConceptMapGenerator',
      parse: _parseNode,
    );
    if (parsed.isFailure) {
      _logger.w('ConceptMapGenerator: no valid nodes: ${parsed.error}');
      return [];
    }

    final seenIds = <String>{};
    final nodes = <ConceptNode>[];
    for (final node in parsed.data!) {
      if (!seenIds.add(node.id)) {
        _logger.w(
          'ConceptMapGenerator: dropping duplicate node id "${node.id}"',
        );
        continue;
      }
      nodes.add(node);
    }
    return nodes;
  }

  ConceptNode? _parseNode(dynamic item) {
    if (item is! Map<String, dynamic>) return null;

    final label = switch (item['label']) {
      final String value => value.trim(),
      _ => '',
    };
    if (label.isEmpty) return null;

    final rawId = switch (item['id']) {
      final String value => value.trim(),
      _ => '',
    };
    final description = switch (item['description']) {
      final String value when value.trim().isNotEmpty => value.trim(),
      _ => null,
    };

    return ConceptNode(
      id: rawId.isEmpty ? IdGenerator.generate('cn') : rawId,
      label: label,
      description: description,
    );
  }

  /// Parses the edge list, dropping edges whose endpoints are not persisted
  /// nodes. A malformed edge never discards valid nodes or edges.
  List<ConceptEdge> _parseEdges(
    Object? rawEdges, {
    required Set<String> nodeIds,
  }) {
    if (rawEdges == null) return [];
    if (rawEdges is! List) {
      _logger.w(
        'ConceptMapGenerator: "edges" was ${rawEdges.runtimeType}, expected a JSON array',
      );
      return [];
    }

    final parsed = LlmJson.mapItems<ConceptEdge>(
      rawEdges,
      context: 'ConceptMapGenerator',
      parse: (item) => _parseEdge(item, nodeIds: nodeIds),
    );
    if (parsed.isFailure) {
      // Every edge was malformed or dangling: keep the valid nodes.
      _logger.w('ConceptMapGenerator: no valid edges: ${parsed.error}');
      return [];
    }
    return parsed.data!;
  }

  ConceptEdge? _parseEdge(dynamic item, {required Set<String> nodeIds}) {
    if (item is! Map<String, dynamic>) return null;

    final fromId = switch (item['fromId']) {
      final String value => value.trim(),
      _ => '',
    };
    final toId = switch (item['toId']) {
      final String value => value.trim(),
      _ => '',
    };
    if (fromId.isEmpty || toId.isEmpty) return null;
    if (!nodeIds.contains(fromId) || !nodeIds.contains(toId)) {
      _logger.w(
        'ConceptMapGenerator: dropping edge "$fromId" -> "$toId" with missing node endpoint',
      );
      return null;
    }

    final relationship = switch (item['relationship']) {
      final String value => value.trim(),
      _ => '',
    };
    return ConceptEdge(fromId: fromId, toId: toId, relationship: relationship);
  }

  String _buildPrompt(String content, String topicTitle) {
    final truncated =
        content.length > 8000 ? '${content.substring(0, 8000)}\n...[truncated]' : content;

    return 'Extract a concept map from the following educational content on "$topicTitle".\n\n'
        'Content:\n$truncated\n\n'
        'Return a JSON object with:\n'
        '- "nodes": array of concepts, each with "id" (string), "label" (short name), '
        'and optional "description" (1-sentence explanation)\n'
        '- "edges": array of relationships, each with "fromId", "toId", '
        'and "relationship" (a short phrase describing how they connect)\n\n'
        'Guidelines:\n'
        '- Include 5-15 key concepts\n'
        '- Show prerequisite, causal, and compositional relationships\n'
        '- Use clear, concise labels\n'
        '- Return ONLY the JSON, no explanation';
  }

  String _buildSystemPrompt(String localeName) {
    return 'You are an expert at extracting knowledge structures from educational content. '
        'Create clear, accurate concept maps that show how ideas relate. '
        'Return valid JSON only. Respond in $localeName when possible.';
  }
}
