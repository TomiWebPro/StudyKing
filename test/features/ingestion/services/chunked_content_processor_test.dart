import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';

class FakeLlmService extends LlmService {
  final String response;

  FakeLlmService(this.response)
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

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
    return Result.success(response);
  }
}

void main() {
  group('ChunkedContentProcessor.splitIntoChunks', () {
    final processor = ChunkedContentProcessor(
      llmService: FakeLlmService('x'),
      localeName: 'en',
    );

    test('returns empty for empty input', () {
      expect(processor.splitIntoChunks(''), isEmpty);
    });

    test('returns a single chunk for short text', () {
      final chunks = processor.splitIntoChunks('Short piece of text.');
      expect(chunks.length, 1);
      expect(chunks.first.text, 'Short piece of text.');
    });

    test('splits long text into multiple chunks', () {
      final longText = List.generate(4000, (i) => 'a').join();
      final chunks = processor.splitIntoChunks(longText);
      expect(chunks.length, greaterThan(1));
      for (var i = 0; i < chunks.length; i++) {
        expect(chunks[i].chunkIndex, i);
      }
    });

    test('splits textbook text at chapter boundaries and detects headings', () {
      final content = 'A' * 1500;
      final textbookText = 'Chapter 1 Introduction to Biology\n\n'
          '$content\n\n'
          'Chapter 2 The Cell Structure\n\n'
          '$content';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.length, greaterThan(1));
      final chapterHeadings = chunks.where((c) => c.heading != null).toList();
      expect(chapterHeadings, isNotEmpty);
      expect(chapterHeadings.any((c) => c.heading!.contains('Chapter 1')), isTrue);
      expect(chapterHeadings.any((c) => c.heading!.contains('Chapter 2')), isTrue);
    });

    test('splits textbook text at numbered section boundaries', () {
      final content = 'B' * 1500;
      final textbookText = '1.1 The Scientific Method\n\n'
          '$content\n\n'
          '2.3 Experimental Results\n\n'
          '$content';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.length, greaterThan(1));
      final numberHeadings = chunks.where((c) => c.heading != null).toList();
      expect(numberHeadings.any((c) => c.heading!.contains('1.1')), isTrue);
      expect(numberHeadings.any((c) => c.heading!.contains('2.3')), isTrue);
    });

    test('hard-splits a single long section to the per-chunk ceiling (#2335)',
        () {
      final textbookText = '# Chapter 1\n'
          '${'a' * 9000}'
          '\n# Chapter 2\n'
          'short';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.length, greaterThan(2));
      for (var i = 0; i < chunks.length; i++) {
        expect(chunks[i].chunkIndex, i);
        expect(
          chunks[i].text.length,
          lessThanOrEqualTo(ChunkedContentProcessor.maxCharsPerChunk),
          reason: 'chunk $i exceeds the ceiling',
        );
      }
      // Order/content preserved and heading metadata kept per piece.
      expect(chunks.map((c) => c.text).join(), contains('a' * 9000));
      expect(chunks.first.heading, contains('Chapter 1'));
      expect(
        chunks.any((c) => c.heading?.contains('Chapter 2') ?? false),
        isTrue,
      );
      expect(chunks.last.text, contains('short'));
    });

    test('keeps the newline before a heading so text is not glued (#2150)',
        () {
      // Long enough to take the section-splitting path (> maxCharsPerChunk)
      // while the first two sections still pack into one chunk, which is
      // where the eaten newline used to glue them together.
      final text = '${'x' * 1000}\n# Chapter 2\n${'y' * 1000}'
          '\n# Chapter 3\n${'z' * 1500}';

      final chunks = processor.splitIntoChunks(text);

      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.text, isNot(contains('x# Chapter 2')),
            reason: 'heading glued onto the previous line: ${chunk.text}');
      }
      expect(
        chunks.any((c) => c.heading?.contains('Chapter 2') ?? false),
        isTrue,
        reason: 'glued heading was no longer detected: '
            '${chunks.map((c) => c.heading).toList()}',
      );
    });

    test('does not split on decimal value at start of prose paragraph', () {
      final content = 'C' * 1500;
      final textbookText = 'The value of pi is approximately 3.14 in math.\n\n'
          '$content\n\n'
          'Another paragraph here.\n\n'
          '$content';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.length, greaterThan(1));
      // "3.14" appears mid-paragraph, should not be detected as a heading
      final falsePositives = chunks.where(
        (c) => c.heading != null && c.heading!.contains('3.14'),
      ).toList();
      expect(falsePositives, isEmpty);
    });
  });

  group('ChunkedContentProcessor.classifyChunks', () {
    test('aggregates LLM votes into a winning topic', () async {
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService('Biology'),
        localeName: 'en',
      );
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'cell biology content'),
        SourceChunk(chunkIndex: 1, text: 'more biology content'),
      ];

      final result = await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology', 'Chemistry'],
        modelId: 'm',
        subjectId: '',
      );

      expect(result.topicId, 'Biology');
      expect(result.confidence, 1.0);
    });

    test('failed chunks count against confidence (#2337)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({'good chunk': 'Biology'}),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
      );
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'good chunk'),
        ...List.generate(
          9,
          (i) => SourceChunk(chunkIndex: i + 1, text: 'bad chunk $i'),
        ),
      ];

      final result = await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology', 'Chemistry'],
        modelId: 'm',
        subjectId: '',
      );

      expect(result.topicId, 'Biology');
      // Only 1 of 10 chunks voted, so confidence must be low, not 1.0.
      expect(result.confidence, closeTo(0.1, 1e-9));
      expect(processor.failedChunkCount, 9);
    });

    test('vote ties resolve deterministically by topic name (#2337)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({
          'chem chunk': 'Chemistry',
          'bio chunk': 'Biology',
        }),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
      );
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'chem chunk'),
        SourceChunk(chunkIndex: 1, text: 'bio chunk'),
      ];

      final result = await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology', 'Chemistry'],
        modelId: 'm',
        subjectId: '',
      );

      expect(result.topicId, 'Biology');
      expect(result.confidence, closeTo(0.5, 1e-9));
    });

    test('returns empty topic when the LLM fails', () async {
      final chunks = [SourceChunk(chunkIndex: 0, text: 'content')];

      // Override chat to fail.
      final failing = _FailingLlmService();
      final failingProcessor = ChunkedContentProcessor(
        llmService: failing,
        localeName: 'en',
      );

      final result = await failingProcessor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      expect(result.topicId, '');
      expect(result.confidence, 0);
      expect(failing.chatCalled, isTrue);
    });
  });

  group('ChunkedContentProcessor.generateConsolidatedSummary', () {
    test('summarizes a single chunk', () async {
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService('summary'),
        localeName: 'en',
      );
      final result = await processor.generateConsolidatedSummary(
        chunks: [SourceChunk(chunkIndex: 0, text: 'content')],
        modelId: 'm',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 'summary');
    });

    test('consolidates multiple chunk summaries', () async {
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService('summary'),
        localeName: 'en',
      );
      final result = await processor.generateConsolidatedSummary(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'one'),
          SourceChunk(chunkIndex: 1, text: 'two'),
        ],
        modelId: 'm',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, isNotEmpty);
      expect(result.data, 'summary');
    });

    test('returns failure when LLM fails for single chunk', () async {
      final failing = _FailingLlmService();
      final processor = ChunkedContentProcessor(
        llmService: failing,
        localeName: 'en',
      );
      final result = await processor.generateConsolidatedSummary(
        chunks: [SourceChunk(chunkIndex: 0, text: 'content')],
        modelId: 'm',
      );
      expect(result.isFailure, isTrue);
    });

    test('returns failure when LLM fails for multiple chunks', () async {
      final failing = _FailingLlmService();
      final processor = ChunkedContentProcessor(
        llmService: failing,
        localeName: 'en',
      );
      final result = await processor.generateConsolidatedSummary(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'one'),
          SourceChunk(chunkIndex: 1, text: 'two'),
        ],
        modelId: 'm',
      );
      expect(result.isFailure, isTrue);
    });

    test('returns success with empty string for empty chunks', () async {
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService('summary'),
        localeName: 'en',
      );
      final result = await processor.generateConsolidatedSummary(
        chunks: [],
        modelId: 'm',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, '');
    });
  });

  group('ChunkedContentProcessor.retry behavior', () {
    test('retries LLM call on failure and succeeds after backoff', () async {
      final fake = _RetryingLlmService(failuresBeforeSuccess: 2);
      final processor = ChunkedContentProcessor(
        llmService: fake,
        localeName: 'en',
        maxRetryAttempts: 3,
        retryInitialDelay: Duration.zero,
      );

      final chunks = [SourceChunk(chunkIndex: 0, text: 'content')];
      await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      // Initial attempt + 2 retries = 3 calls
      expect(fake.chatCallCount, 3);
    });

    test('increments failedChunkCount when all retries are exhausted', () async {
      final processor = ChunkedContentProcessor(
        llmService: _FailingLlmService(),
        localeName: 'en',
        maxRetryAttempts: 2,
        retryInitialDelay: Duration.zero,
      );

      final chunks = [SourceChunk(chunkIndex: 0, text: 'content')];
      await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      expect(processor.failedChunkCount, 1);
    });

    test('reset clears failedChunkCount', () async {
      final processor = ChunkedContentProcessor(
        llmService: _FailingLlmService(),
        localeName: 'en',
        maxRetryAttempts: 1,
        retryInitialDelay: Duration.zero,
      );

      final chunks = [SourceChunk(chunkIndex: 0, text: 'content')];
      await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      expect(processor.failedChunkCount, 1);
      processor.reset();
      expect(processor.failedChunkCount, 0);
    });

    test('does not increment failedChunkCount on success', () async {
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService('Biology'),
        localeName: 'en',
        maxRetryAttempts: 3,
        retryInitialDelay: Duration.zero,
      );

      final chunks = [SourceChunk(chunkIndex: 0, text: 'content')];
      await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      expect(processor.failedChunkCount, 0);
    });

    test('does not retry a permanent auth failure (#2233)', () async {
      final fake = _ScriptedLlmService([
        Result.failure('Invalid API key',
            errorKind: ResultErrorKind.auth),
      ]);
      final processor = ChunkedContentProcessor(
        llmService: fake,
        localeName: 'en',
        maxRetryAttempts: 3,
        retryInitialDelay: Duration.zero,
      );

      await processor.classifyChunks(
        chunks: [SourceChunk(chunkIndex: 0, text: 'content')],
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      expect(fake.chatCallCount, 1);
      expect(processor.failedChunkCount, 1);
    });

    test('a raw 401 without a stamped kind is not retried (#2233)', () async {
      final fake = _ScriptedLlmService([
        Result.failure('HTTP 401 Unauthorized'),
      ]);
      final processor = ChunkedContentProcessor(
        llmService: fake,
        localeName: 'en',
        maxRetryAttempts: 3,
        retryInitialDelay: Duration.zero,
      );

      await processor.classifyChunks(
        chunks: [SourceChunk(chunkIndex: 0, text: 'content')],
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      expect(fake.chatCallCount, 1);
    });

    test('retries a transient rate-limited failure (#2233)', () async {
      final fake = _ScriptedLlmService([
        Result.failure('Too many requests',
            errorKind: ResultErrorKind.rateLimited),
        Result.success('Biology'),
      ]);
      final processor = ChunkedContentProcessor(
        llmService: fake,
        localeName: 'en',
        maxRetryAttempts: 3,
        retryInitialDelay: Duration.zero,
      );

      final result = await processor.classifyChunks(
        chunks: [SourceChunk(chunkIndex: 0, text: 'content')],
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );

      expect(fake.chatCallCount, 2);
      expect(result.topicId, 'Biology');
    });

    test('cancel during backoff prevents the next LLM call (#2233)',
        () async {
      final fake = _ScriptedLlmService([
        Result.failure('Too many requests',
            errorKind: ResultErrorKind.rateLimited),
        Result.success('Biology'),
      ]);
      final processor = ChunkedContentProcessor(
        llmService: fake,
        localeName: 'en',
        maxRetryAttempts: 3,
        retryInitialDelay: const Duration(milliseconds: 200),
      );

      final pending = processor.classifyChunks(
        chunks: [SourceChunk(chunkIndex: 0, text: 'content')],
        possibleTopics: ['Biology'],
        modelId: 'm',
        subjectId: '',
      );
      // Let the first call fail and the backoff start, then cancel.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      processor.cancel();
      await pending;

      expect(fake.chatCallCount, 1);
    });
  });

  group('QuestionParser', () {
    final parser = QuestionParser();

    test('parses a JSON array of questions', () {
      final result = parser.parse('[{"text":"q1"},{"text":"q2"}]');
      expect(result.length, 2);
      expect(result.first['text'], 'q1');
    });

    test('parses fenced JSON', () {
      final result = parser.parse('```json\n[{"text":"q1"}]\n```');
      expect(result.length, 1);
    });

    test('returns empty on invalid input', () {
      final result = parser.parse('not json at all');
      expect(result, isEmpty);
    });
  });

  group('ChunkedContentProcessor.generateQuestionsFromChunks caps', () {
    test('clamps a dense chunk to maxQuestionsPerChunk (K)', () async {
      // A dense page makes the LLM dump hundreds of questions in one response.
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService(_questionBankJson(200)),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );

      final result = await processor.generateQuestionsFromChunks(
        chunks: [SourceChunk(chunkIndex: 0, text: 'dense page')],
        modelId: 'm',
        questionParser: QuestionParser(),
      );

      // Per-chunk cap (K) bounds the bank even when the LLM over-generates.
      expect(result.length, ChunkedContentProcessor.maxQuestionsPerChunk);
    });

    test('caps total questions across chunks to maxQuestionsPerSource (M)',
        () async {
      // 7 chunks × K(8) = 56 > M(48); the per-source cap must stop at 48 and
      // skip the remaining chunks (early break saves tokens).
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService(_questionBankJson(200)),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );

      final chunks = List.generate(
        7,
        (i) => SourceChunk(chunkIndex: i, text: 'chunk $i'),
      );
      final result = await processor.generateQuestionsFromChunks(
        chunks: chunks,
        modelId: 'm',
        questionParser: QuestionParser(),
      );

      expect(result.length, ChunkedContentProcessor.maxQuestionsPerSource);
    });

    test('does not clamp when the LLM returns within caps', () async {
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService(_questionBankJson(5)),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );

      final result = await processor.generateQuestionsFromChunks(
        chunks: [SourceChunk(chunkIndex: 0, text: 'normal page')],
        modelId: 'm',
        questionParser: QuestionParser(),
      );

      expect(result.length, 5);
    });
  });
}

/// Builds a JSON array of [n] minimal, valid question objects for cap tests.
String _questionBankJson(int n) {
  final items = List.generate(n, (i) => jsonEncode({
        'text': 'Question $i',
        'type': 'singleChoice',
        'correctAnswer': 'a',
        'options': ['a', 'b'],
        'explanation': 'explanation $i',
      }));
  return '[${items.join(',')}]';
}

class _FailingLlmService extends LlmService {
  bool chatCalled = false;

  _FailingLlmService()
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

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
    chatCalled = true;
    return Result.failure('llm down');
  }
}

/// Fake LLM service that replays scripted [Result]s in order (repeating the
/// last one) and counts calls, so retry classification can be asserted
/// per attempt (#2233).
class _ScriptedLlmService extends LlmService {
  final List<Result<String>> results;
  int chatCallCount = 0;

  _ScriptedLlmService(this.results)
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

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
    final index =
        chatCallCount < results.length ? chatCallCount : results.length - 1;
    chatCallCount++;
    return results[index];
  }
}

/// Fake LLM service that fails [failuresBeforeSuccess] times, then succeeds.
/// Used to verify retry-with-backoff behaviour in [ChunkedContentProcessor].
class _RetryingLlmService extends LlmService {
  int chatCallCount = 0;
  final int failuresBeforeSuccess;

  _RetryingLlmService({required this.failuresBeforeSuccess})
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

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
    chatCallCount++;
    if (chatCallCount <= failuresBeforeSuccess) {
      return Result.failure('rate limited');
    }
    return Result.success('Biology');
  }
}

/// Fake LLM that succeeds with a scripted response when the prompt
/// contains the mapped marker, and fails otherwise. Lets a test make
/// exactly some chunks classify and the rest fail (#2337).
class _ContentBasedLlmService extends LlmService {
  final Map<String, String> responsesByMarker;

  _ContentBasedLlmService(this.responsesByMarker)
      : super(config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
          baseUrl: '',
          model: 'm',
        ));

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
    for (final entry in responsesByMarker.entries) {
      if (message.contains(entry.key)) {
        return Result.success(entry.value);
      }
    }
    return Result.failure('llm down for this chunk');
  }
}
