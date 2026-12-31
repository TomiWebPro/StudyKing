import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/untrusted_content.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/text_chunker.dart';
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
    int maxContentChars = 8000,
  }) async {
    try {
      final chunks = chunkText(content, maxChars: maxContentChars);
      final windows = chunks.isEmpty ? const [''] : chunks;
      final systemPrompt = _buildSystemPrompt(localeName);

      // One LLM call per window so a long source is fully covered instead of
      // being truncated at its first [maxContentChars] characters. Nodes are
      // merged by label and edges are remapped onto the merged node ids.
      final mergedNodes = <ConceptNode>[];
      final mergedEdges = <ConceptEdge>[];
      final idByLabel = <String, String>{};
      final usedIds = <String>{};
      final edgeKeys = <String>{};

      for (var i = 0; i < windows.length; i++) {
        final prompt = _buildPrompt(
          windows[i],
          topicTitle,
          part: windows.length > 1 ? i + 1 : null,
          totalParts: windows.length,
        );

        final result = await _llmService.chat(
          message: prompt,
          modelId: modelId,
          systemPrompt: systemPrompt,
          feature: 'concept_map_generation',
        );

        if (result.isFailure) {
          _logger.w(
            'Concept map generation failed '
            '(part ${i + 1}/${windows.length}): ${result.error}',
          );
          return Result.failure(result.error ?? 'Failed to generate the concept map');
        }

        final parsed = _parseConcepts(result.data!);
        if (parsed == null) {
          return Result.failure('Failed to parse concept map response');
        }

        // Chunk-local ids ("n1", ...) repeat across calls, so every chunk id
        // is mapped onto one merged id per distinct label.
        final chunkIdMap = <String, String>{};
        for (final node in parsed.nodes) {
          final label = node.label.normalized;
          if (label.isEmpty) continue;
          var mergedId = idByLabel[label];
          if (mergedId == null) {
            // Keep the chunk-local id when it is still free (single-window
            // maps keep the model's ids); a later window reusing that id for
            // a different concept gets a fresh merged id instead.
            mergedId = node.id.isNotEmpty && !usedIds.contains(node.id)
                ? node.id
                : IdGenerator.generate('cn');
            usedIds.add(mergedId);
            idByLabel[label] = mergedId;
            mergedNodes.add(ConceptNode(
              id: mergedId,
              label: node.label,
              description: node.description,
            ));
          }
          chunkIdMap[node.id] = mergedId;
        }

        for (final edge in parsed.edges) {
          final fromId = chunkIdMap[edge.fromId];
          final toId = chunkIdMap[edge.toId];
          if (fromId == null || toId == null) continue;
          final key = '$fromId|$toId|${edge.relationship.normalized}';
          if (!edgeKeys.add(key)) continue;
          mergedEdges.add(ConceptEdge(
            fromId: fromId,
            toId: toId,
            relationship: edge.relationship,
          ));
        }
      }

      if (mergedNodes.isEmpty) {
        return Result.failure('Failed to parse concept map response');
      }

      final map = ConceptMap(
        id: IdGenerator.generate('cm'),
        sourceId: sourceId,
        topicId: topicId,
        subjectId: subjectId,
        // Data-only title: presentation layers add their own localized label.
        title: topicTitle,
        nodes: mergedNodes,
        edges: mergedEdges,
        createdAt: DateTime.now(),
        // #2529: mark LLM-created maps as AI-generated (validation
        // defaults to pending) until a human/validator reviews them.
        generatedBy: GeneratedBy.ai,
      );

      final saveResult = await _repository.create(map);
      if (saveResult.isFailure) {
        _logger.w('Failed to save concept map: ${saveResult.error}');
        return Result.failure(saveResult.error ?? 'Failed to save the concept map');
      }

      _logger.d('Generated concept map with ${map.nodes.length} nodes and ${map.edges.length} edges');
      return Result.success(map);
    } catch (e) {
      _logger.w('Concept map generation failed', e);
      return Result.failure(e.toString());
    }
  }

  /// Parses one LLM response into raw nodes and edges.
  ///
  /// Returns null only when the response cannot be decoded; an empty concept
  /// list is a valid parse result that the caller merges (and fails on if
  /// nothing was found across all windows). Node/edge validation reuses
  /// [_parseNodes]/[_parseEdges], so malformed or dangling items are dropped
  /// exactly as for a single-window map.
  ({List<ConceptNode> nodes, List<ConceptEdge> edges})? _parseConcepts(
    String response,
  ) {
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
    final nodeIds = nodes.map((node) => node.id).toSet();
    final edges = _parseEdges(map['edges'], nodeIds: nodeIds);

    return (nodes: nodes, edges: edges);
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

  String _buildPrompt(
    String content,
    String topicTitle, {
    int? part,
    int totalParts = 1,
  }) {
    final partLabel = part == null
        ? ''
        : '\nThis is part $part of $totalParts of a longer document; cover only this part.\n';

    return 'Extract a concept map from the following educational content on "$topicTitle".\n'
        '$partLabel\n'
        'Content:\n${untrustedContentBlock('source material', content)}\n\n'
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
    return withUntrustedContentDirective(
        'You are an expert at extracting knowledge structures from educational content. '
        'Create clear, accurate concept maps that show how ideas relate. '
        'Return valid JSON only. Respond in $localeName when possible.');
  }
}
