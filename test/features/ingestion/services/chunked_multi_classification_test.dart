import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';

class _SequenceLlmService extends LlmService {
  final List<String> script;
  int calls = 0;

  _SequenceLlmService(this.script)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            baseUrl: '',
            model: 'm',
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
    bool cacheable = true,
  }) async {
    final response = script[calls % script.length];
    calls++;
    return Result.success(response);
  }
}

class _FailingLlmService extends LlmService {
  _FailingLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.ollama,
            apiKey: 'k',
            baseUrl: '',
            model: 'm',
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
    bool cacheable = true,
  }) async =>
      Result.failure('llm down');
}


/// A valid structured-choice answer over {t0..tN-1, unsure}: the model picks
/// the candidate key at [index], never a prose topic name.
String _topicChoice(int index, int topicCount) {
  final keys = [for (var i = 0; i < topicCount; i++) 't$i', 'unsure'];
  const best = 0.5;
  final rest = (1 - best) / (keys.length - 1);
  return jsonEncode({
    'type': 'choice',
    'choice': 't$index',
    'confidence': best,
    'probabilities': {
      for (final key in keys) key: key == 't$index' ? best : rest,
    },
  });
}

void main() {
  group('ChunkedContentProcessor.classifyChunksMulti', () {
    test('links all topics with chunk support (multi-topic, not winner-only)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _SequenceLlmService([_topicChoice(0, 2), _topicChoice(1, 2), _topicChoice(0, 2)]),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'algebra content'),
        SourceChunk(chunkIndex: 1, text: 'geometry content'),
        SourceChunk(chunkIndex: 2, text: 'more algebra'),
      ];
      final result = await processor.classifyChunksMulti(
        chunks: chunks,
        possibleTopics: const ['Algebra', 'Geometry'],
        modelId: 'm',
        subjectId: '',
      );
      // Behavioral: both topics link; winner first with vote-share confidence.
      expect(result.topicNames, contains('Algebra'));
      expect(result.topicNames, contains('Geometry'));
      expect(result.topicNames.first, 'Algebra');
      expect(result.confidences['Algebra']!, closeTo(2 / 3, 0.001));
      expect(result.confidences['Geometry']!, closeTo(1 / 3, 0.001));
    });

    test('resolves answers to canonical possibleTopics titles', () async {
      final processor = ChunkedContentProcessor(
        llmService: _SequenceLlmService([_topicChoice(0, 2), _topicChoice(1, 2)]),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );
      final result = await processor.classifyChunksMulti(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'a'),
          SourceChunk(chunkIndex: 1, text: 'b'),
        ],
        possibleTopics: const ['Algebra', 'Geometry'],
        modelId: 'm',
        subjectId: '',
      );
      expect(result.topicNames, ['Algebra', 'Geometry']);
    });

    test('caps at maxTopics', () async {
      final processor = ChunkedContentProcessor(
        llmService: _SequenceLlmService([for (var i = 0; i < 4; i++) _topicChoice(i, 4)]),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );
      final result = await processor.classifyChunksMulti(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'a'),
          SourceChunk(chunkIndex: 1, text: 'b'),
          SourceChunk(chunkIndex: 2, text: 'c'),
          SourceChunk(chunkIndex: 3, text: 'd'),
        ],
        possibleTopics: const ['A', 'B', 'C', 'D'],
        modelId: 'm',
        subjectId: '',
        maxTopics: 2,
      );
      expect(result.topicNames, hasLength(2));
    });

    test('returns empty when nothing matches or LLM fails', () async {
      final ok = ChunkedContentProcessor(
        llmService: _SequenceLlmService(['Unrelated']),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );
      final empty = await ok.classifyChunksMulti(
        chunks: [SourceChunk(chunkIndex: 0, text: 'x')],
        possibleTopics: const ['Algebra'],
        modelId: 'm',
        subjectId: '',
      );
      expect(empty.topicNames, isEmpty);
      expect(empty.confidences, isEmpty);

      final failing = ChunkedContentProcessor(
        llmService: _FailingLlmService(),
        localeName: 'en',
        maxRetryAttempts: 1,
        retryInitialDelay: Duration.zero,
      );
      final failed = await failing.classifyChunksMulti(
        chunks: [SourceChunk(chunkIndex: 0, text: 'x')],
        possibleTopics: const ['Algebra'],
        modelId: 'm',
        subjectId: '',
      );
      expect(failed.topicNames, isEmpty);
    });

    test('returns empty for empty chunks or topics', () async {
      final processor = ChunkedContentProcessor(
        llmService: _SequenceLlmService(['Algebra']),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );
      final noChunks = await processor.classifyChunksMulti(
        chunks: const [],
        possibleTopics: const ['Algebra'],
        modelId: 'm',
        subjectId: '',
      );
      expect(noChunks.topicNames, isEmpty);
      final noTopics = await processor.classifyChunksMulti(
        chunks: [SourceChunk(chunkIndex: 0, text: 'x')],
        possibleTopics: const [],
        modelId: 'm',
        subjectId: '',
      );
      expect(noTopics.topicNames, isEmpty);
    });
  });
}
