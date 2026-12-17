import 'dart:convert';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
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
          return Result.failure(result.error!);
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
            mergedId = IdGenerator.generate('cn');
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
        title: 'Concept Map: $topicTitle',
        nodes: mergedNodes,
        edges: mergedEdges,
        createdAt: DateTime.now(),
      );

      final saveResult = await _repository.create(map);
      if (saveResult.isFailure) {
        _logger.w('Failed to save concept map: ${saveResult.error}');
        return Result.failure(saveResult.error!);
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
  /// Returns null only when the response is malformed; an empty concept list
  /// is a valid parse result that the caller merges (and fails on if nothing
  /// was found across all windows).
  ({List<ConceptNode> nodes, List<ConceptEdge> edges})? _parseConcepts(
    String response,
  ) {
    try {
      final cleaned = response
          .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();

      final decoded = jsonDecode(cleaned);
      final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

      final nodesList = map['nodes'] as List<dynamic>? ?? [];
      final edgesList = map['edges'] as List<dynamic>? ?? [];

      final nodes = nodesList.map((item) {
        final m = item as Map<String, dynamic>;
        return ConceptNode(
          id: m['id'] as String? ?? IdGenerator.generate('cn'),
          label: m['label'] as String? ?? '',
          description: m['description'] as String?,
        );
      }).toList();

      final edges = edgesList.map((item) {
        final m = item as Map<String, dynamic>;
        return ConceptEdge(
          fromId: m['fromId'] as String? ?? '',
          toId: m['toId'] as String? ?? '',
          relationship: m['relationship'] as String? ?? '',
        );
      }).toList();

      return (nodes: nodes, edges: edges);
    } catch (e) {
      _logger.w('Failed to parse concept map response', e);
      return null;
    }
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
        'Content:\n$content\n\n'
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
