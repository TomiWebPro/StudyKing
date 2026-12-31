import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/services/jev_document_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/data/models/source_chunk.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/services/chunked_content_processor.dart';
import '../../../helpers/recording_llm.dart';

class FakeLlmService extends LlmService {
  final String response;
  final calls = <String>[];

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
    bool cacheable = true,
  }) async {
    calls.add(modelId);
    return Result.success(response);
  }
}

/// A valid structured topic answer for the LLM classifier: a choice over the
/// candidate keys `t0..tN` it was prompted with, never free text (#3304).
String topicChoiceAnswer(
  List<String> topics,
  String title, {
  double confidence = 0.9,
}) {
  final chosen = topics.indexOf(title);
  assert(chosen >= 0, '$title is not one of $topics');
  return jsonEncode({
    'type': 'choice',
    'choice': 't$chosen',
    'confidence': confidence,
    'probabilities': {
      for (var i = 0; i < topics.length; i++) 't$i': i == chosen ? confidence : 0,
      'unsure': 1 - confidence,
    },
  });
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
        // #1315: the ceiling holds even without any section structure.
        expect(
          chunks[i].text.length,
          lessThanOrEqualTo(ChunkedContentProcessor.maxCharsPerChunk),
          reason: 'chunk $i exceeds the ceiling',
        );
      }
    });

    test('splits at markdown chapter boundaries and detects headings', () {
      final content = 'A' * 1500;
      final textbookText = '# Chapter 1 Introduction to Biology\n\n'
          '$content\n\n'
          '# Chapter 2 The Cell Structure\n\n'
          '$content';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.length, greaterThan(1));
      final chapterHeadings = chunks.where((c) => c.heading != null).toList();
      expect(chapterHeadings, isNotEmpty);
      expect(chapterHeadings.any((c) => c.heading!.contains('Chapter 1')), isTrue);
      expect(chapterHeadings.any((c) => c.heading!.contains('Chapter 2')), isTrue);
    });

    test('plain-text chapter keywords are not structure (no locale table)',
        () {
      final content = 'A' * 1500;
      // Same lines without Markdown: the words "Chapter"/"Section" are a
      // language-specific guess, so they must not start sections or label
      // headings (#2155 direction: one locale-agnostic classifier).
      final textbookText = 'Chapter 1 Introduction to Biology\n\n'
          '$content\n\n'
          'Chapter 2 The Cell Structure\n\n'
          '$content';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.every((c) => c.heading == null), isTrue);
    });

    test('splits at multi-level numbered section boundaries', () {
      final content = 'B' * 1500;
      final textbookText = '1.1.1 The Scientific Method\n\n'
          '$content\n\n'
          '2.3.1 Experimental Results\n\n'
          '$content';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.length, greaterThan(1));
      final numberHeadings = chunks.where((c) => c.heading != null).toList();
      expect(numberHeadings.any((c) => c.heading == 'The Scientific Method'), isTrue);
      expect(numberHeadings.any((c) => c.heading == 'Experimental Results'), isTrue);
    });

    test('2.3.4 Deep Dive still splits with heading Deep Dive (#2155)', () {
      final content = 'b' * 1500;
      final textbookText = '2.3.4 Deep Dive\n\n'
          '$content\n\n'
          '2.3.5 Next Topic\n\n'
          '$content';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.length, greaterThan(1));
      expect(chunks.any((c) => c.heading == 'Deep Dive'), isTrue);
      expect(chunks.any((c) => c.heading == 'Next Topic'), isTrue);
    });

    test('line-start decimal prose is neither split nor labeled (#2155)', () {
      final textbookText = '${'alpha ' * 400}\n\n'
          '3.14 is the value of pi.\n\n'
          '${'beta ' * 400}';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.every((c) => c.heading == null), isTrue);
      // No section started at the decimal line: the paragraph stays attached
      // to the preceding prose instead of leading its own chunk.
      expect(chunks.any((c) => c.text.startsWith('3.14')), isFalse);
    });

    test('ambiguous decimal-like line returns null, never a guessed heading',
        () {
      final content = 'd' * 1500;
      for (final line in ['3.14 Pi constants', '1.1 Introduction']) {
        final textbookText = '$line\n\n$content\n\n$content';

        final chunks = processor.splitIntoChunks(textbookText);

        expect(
          chunks.every((c) => c.heading == null),
          isTrue,
          reason: '"$line" is indistinguishable from a decimal from '
              'structure alone and must not be guessed as a heading',
        );
      }
    });

    test('uncased scripts are not all-caps headings (#2592)', () {
      for (final uncased in ['第一章 绪论', 'الفصل الأول']) {
        final textbookText = '2.3.4 Deep Dive\n\n'
            '${'x' * 1500}\n\n'
            '$uncased\n\n'
            '${'y' * 1500}';

        final chunks = processor.splitIntoChunks(textbookText);

        expect(
          chunks.any((c) => c.heading == uncased),
          isFalse,
          reason: '"$uncased" has no letter case, so it is not an '
              'all-caps heading',
        );
      }
    });

    test('short all-caps line in a cased script keeps its heading style', () {
      final content = 'x' * 1500;
      final textbookText = '2.3.4 Deep Dive\n\n'
          '$content\n\n'
          'INTRODUCTION\n\n'
          '${'y' * 1500}';

      final chunks = processor.splitIntoChunks(textbookText);

      expect(chunks.any((c) => c.heading == 'INTRODUCTION'), isTrue);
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
    test('only uncertain chunks fall back and all votes count', () async {
      final llm = FakeLlmService(topicChoiceAnswer(['Biology', 'Physics'], 'Physics'));
      final processor = ChunkedContentProcessor(
        llmService: llm,
        localeName: 'en',
        jev: JevDocumentService(
          key: const ApiCredential('key'),
          client: MockClient((request) async {
            final uncertain = jsonDecode(request.body)['state'] == 'mixed';
            return http.Response(jsonEncode({
              'answers': {
                'topic': {
                  'type': 'choice', 'choice': uncertain ? 'unsure' : 't0',
                  'confidence': .99,
                  'probabilities': uncertain
                      ? {'t0': .01, 't1': 0, 'unsure': .99}
                      : {'t0': .95, 't1': .04, 'unsure': .01},
                },
              },
            }), 200);
          }),
        ),
      );
      final result = await processor.classifyChunks(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'Cells'),
          SourceChunk(chunkIndex: 1, text: 'mixed'),
          SourceChunk(chunkIndex: 2, text: 'Plants'),
        ],
        possibleTopics: ['Biology', 'Physics'],
        modelId: 'fallback', subjectId: 'science',
      );
      expect(llm.calls, ['fallback']);
      expect(result.topicId, 'Biology');
      expect(result.confidence, 2 / 3);
      // The LLM answered one chunk (for the losing topic), so it attempted a
      // vote but contributed none to the winner's provenance.
      expect(result.classifier, 'jev');
      expect(result.classifierTallies['jev'], (votes: 2, attempted: 2));
      expect(result.classifierTallies['llm'], (votes: 0, attempted: 1));
      expect(processor.failedChunkCount, 0);
      // The per-chunk answers are exposed for per-artefact attribution
      // (#3502, positional over the study chunks per #2232): Jev answered
      // chunk 0 and 2, the LLM answered chunk 1.
      expect(result.chunkTopics, ['Biology', 'Physics', 'Biology']);
    });

    test('chunkTopics leaves an empty slot for a chunk without a valid '
        'structured answer (#3502)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({
          'cells chunk': topicChoiceAnswer(['Biology', 'Physics'], 'Biology'),
          'motion chunk': topicChoiceAnswer(['Biology', 'Physics'], 'Physics'),
          'prose chunk': 'I am not sure, maybe Biology?',
        }),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
      );
      final result = await processor.classifyChunks(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'cells chunk'),
          SourceChunk(chunkIndex: 1, text: 'motion chunk'),
          SourceChunk(chunkIndex: 2, text: 'prose chunk'),
        ],
        possibleTopics: ['Biology', 'Physics'],
        modelId: 'm',
        subjectId: '',
      );
      expect(result.chunkTopics, ['Biology', 'Physics', '']);
    });

    test('case and punctuation variants resolve by candidate key, not '
        'containment', () async {
      // Jev answers the exact candidate title and the LLM answers the same
      // candidate through its key. Both votes land on one topic, so the
      // winner is persisted with confidence 1.0 instead of a split 0.5
      // (architect marker: mixed-classifier-topic-tally, #3304).
      final llm = FakeLlmService(topicChoiceAnswer(['Biology', 'Physics'], 'Biology'));
      final processor = ChunkedContentProcessor(
        llmService: llm,
        localeName: 'en',
        jev: JevDocumentService(
          key: const ApiCredential('key'),
          client: MockClient((request) async {
            final uncertain = jsonDecode(request.body)['state'] == 'mixed';
            if (uncertain) return http.Response(jsonEncode({'answers': {}}), 200);
            return http.Response(jsonEncode({
              'answers': {
                'topic': {
                  'type': 'choice', 'choice': 't0', 'confidence': .99,
                  'probabilities': {'t0': .99, 't1': .005, 'unsure': .005},
                },
              },
            }), 200);
          }),
        ),
      );
      final result = await processor.classifyChunks(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'Cells'),
          SourceChunk(chunkIndex: 1, text: 'mixed'),
        ],
        possibleTopics: ['Biology', 'Physics'],
        modelId: 'fallback', subjectId: 'science',
      );
      expect(llm.calls, ['fallback']);
      expect(result.topicId, 'Biology');
      expect(result.confidence, 1.0);
      expect(result.classifier, 'jev+llm');
    });

    test('a prose "maybe Biology" answer casts no vote (#3304)', () async {
      // One valid choice and one prose answer that mentions Biology. Prose is
      // not a structured choice, so it must not be scraped into a second
      // Biology vote: the winner keeps 1 of 2 attempted chunks.
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({
          'choice chunk': topicChoiceAnswer(['Biology', 'Physics'], 'Biology'),
          'prose chunk': 'I am not sure, maybe Biology?',
        }),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
      );
      final result = await processor.classifyChunks(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'choice chunk'),
          SourceChunk(chunkIndex: 1, text: 'prose chunk'),
        ],
        possibleTopics: ['Biology', 'Physics'],
        modelId: 'm',
        subjectId: '',
      );
      expect(result.topicId, 'Biology');
      expect(result.confidence, 0.5);
      expect(result.classifierTallies['llm'], (votes: 1, attempted: 2));
      expect(processor.failedChunkCount, 0);
    });

    test('confidence is the share of attempted chunks agreeing with the '
        'winner, never a classifier probability', () async {
      // 5 chunks: Jev votes Biology twice, the LLM votes Biology once and a
      // different topic once, and one LLM call fails. Confidence is
      // 3 agreed / 5 attempted - one documented meaning for every path
      // (architect marker: mixed-classifier-topic-tally, #3304).
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({
          'llm-biology': topicChoiceAnswer(['Biology', 'Chemistry'], 'Biology'),
          'llm-chemistry': topicChoiceAnswer(['Biology', 'Chemistry'], 'Chemistry'),
        }),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
        jev: JevDocumentService(
          key: const ApiCredential('key'),
          client: MockClient((request) async {
            final text = jsonDecode(request.body)['state'];
            if (text != 'jev-one' && text != 'jev-two') {
              return http.Response(jsonEncode({'answers': {}}), 200);
            }
            return http.Response(jsonEncode({
              'answers': {
                'topic': {
                  'type': 'choice', 'choice': 't0', 'confidence': .97,
                  'probabilities': {'t0': .97, 't1': .02, 'unsure': .01},
                },
              },
            }), 200);
          }),
        ),
      );
      final result = await processor.classifyChunks(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'jev-one'),
          SourceChunk(chunkIndex: 1, text: 'jev-two'),
          SourceChunk(chunkIndex: 2, text: 'llm-biology'),
          SourceChunk(chunkIndex: 3, text: 'llm-chemistry'),
          SourceChunk(chunkIndex: 4, text: 'llm-fails'),
        ],
        possibleTopics: ['Biology', 'Chemistry'],
        modelId: 'fallback', subjectId: 'science',
      );
      expect(result.topicId, 'Biology');
      expect(result.confidence, closeTo(3 / 5, 1e-9));
      expect(result.classifier, 'jev+llm');
      expect(result.classifierTallies['jev'], (votes: 2, attempted: 2));
      expect(result.classifierTallies['llm'], (votes: 1, attempted: 3));
      expect(processor.failedChunkCount, 1);
    });

    test('aggregates LLM votes into a winning topic', () async {
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService(topicChoiceAnswer(['Biology', 'Chemistry'], 'Biology')),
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
        llmService: _ContentBasedLlmService({
          'good chunk': topicChoiceAnswer(['Biology', 'Chemistry'], 'Biology'),
        }),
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

    test('keeps each chunk\'s own topic alongside the winning topic '
        '(#2232)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({
          'first bio chunk':
              topicChoiceAnswer(['Biology', 'Chemistry'], 'Biology'),
          'chem chunk': topicChoiceAnswer(['Biology', 'Chemistry'], 'Chemistry'),
          'second bio chunk':
              topicChoiceAnswer(['Biology', 'Chemistry'], 'Biology'),
        }),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
      );
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'first bio chunk'),
        SourceChunk(chunkIndex: 1, text: 'chem chunk'),
        SourceChunk(chunkIndex: 2, text: 'second bio chunk'),
      ];

      final result = await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology', 'Chemistry'],
        modelId: 'm',
        subjectId: '',
      );

      expect(result.topicId, 'Biology');
      // Per-chunk answers survive instead of collapsing to the winner, so
      // the pipeline can tag each question with its chunk's topic.
      expect(result.chunkTopics, ['Biology', 'Chemistry', 'Biology']);
    });

    test('per-chunk topics stay aligned with study chunks when boilerplate '
        'is filtered (#2232)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({}),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
        jev: JevDocumentService(
          key: const ApiCredential('key'),
          client: MockClient((request) async {
            final state = jsonDecode(request.body)['state'] as String;
            final isBoilerplate = state == 'page footer';
            final index = switch (state) {
              'page footer' => 1,
              'plant note' => 2,
              _ => 0,
            };
            return http.Response(
              jsonEncode({
                'answers': {
                  'topic': {
                    'type': 'choice',
                    'choice': 't$index',
                    'confidence': .97,
                    'probabilities': {
                      't0': index == 0 ? .97 : .01,
                      't1': index == 1 ? .97 : .01,
                      't2': index == 2 ? .97 : .01,
                      'unsure': .01,
                    },
                  },
                  'material': {
                    'type': 'choice',
                    'choice': isBoilerplate ? 'boilerplate' : 'study',
                    'confidence': 1,
                    'probabilities': {
                      'study': isBoilerplate ? 0 : 1,
                      'boilerplate': isBoilerplate ? 1 : 0,
                      'unsure': 0,
                    },
                  },
                },
              }),
              200,
            );
          }),
        ),
      );
      final chunks = [
        SourceChunk(chunkIndex: 0, text: 'cell note'),
        SourceChunk(chunkIndex: 1, text: 'page footer'),
        SourceChunk(chunkIndex: 2, text: 'plant note'),
      ];

      final result = await processor.classifyChunks(
        chunks: chunks,
        possibleTopics: ['Biology', 'Physics', 'Chemistry'],
        modelId: 'm',
        subjectId: 'science',
      );

      expect(result.studyChunks, [chunks[0], chunks[2]]);
      // Positional over the retained chunks: chunk 0 is Biology, chunk 2 is
      // Chemistry - the filtered boilerplate chunk never shifts their
      // answers onto a neighbour.
      expect(result.chunkTopics, ['Biology', 'Chemistry']);
    });

    test(
      'boilerplate chunks neither vote nor dilute confidence (#3799)',
      () async {
        // Jev marks two of three chunks as boilerplate while answering them
        // "Biology"; the remaining study chunk answers "Chemistry". Only the
        // study chunk may vote, so the source persists Chemistry at 1.0 - not
        // Biology at 2/3 from chunks that are excluded from study content.
        final processor = ChunkedContentProcessor(
          llmService: FakeLlmService('unused'),
          localeName: 'en',
          jev: JevDocumentService(
            key: const ApiCredential('key'),
            client: MockClient((request) async {
              final text = jsonDecode(request.body)['state'];
              final boilerplate = text != 'study chunk';
              return http.Response(
                jsonEncode({
                  'answers': {
                    'topic': {
                      'type': 'choice',
                      'choice': boilerplate ? 't0' : 't1',
                      'confidence': .99,
                      'probabilities': boilerplate
                          ? {'t0': .99, 't1': 0, 'unsure': .01}
                          : {'t0': 0, 't1': .99, 'unsure': .01},
                    },
                    'material': {
                      'type': 'choice',
                      'choice': boilerplate ? 'boilerplate' : 'study',
                      'confidence': 1,
                      'probabilities': boilerplate
                          ? {'study': 0, 'boilerplate': 1, 'unsure': 0}
                          : {'study': 1, 'boilerplate': 0, 'unsure': 0},
                    },
                  },
                }),
                200,
              );
            }),
          ),
        );
        final result = await processor.classifyChunks(
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'credits'),
            SourceChunk(chunkIndex: 1, text: 'footer'),
            SourceChunk(chunkIndex: 2, text: 'study chunk'),
          ],
          possibleTopics: ['Biology', 'Chemistry'],
          modelId: 'fallback',
          subjectId: 'science',
        );
        expect(result.topicId, 'Chemistry');
        expect(result.confidence, 1.0);
        expect(result.classifierTallies['jev'], (votes: 1, attempted: 1));
        expect(result.studyChunks, hasLength(1));
        expect(result.studyChunks!.single.text, 'study chunk');
      },
    );

    test('failed study chunks still count against confidence when '
        'boilerplate is excluded (#3799)', () async {
      // 2 boilerplate chunks answering Biology plus 2 study chunks where one
      // answers Chemistry and one fails: confidence is 1 of 2 voting chunks -
      // boilerplate is excluded but failures among the study content still
      // count (#2337 semantics preserved).
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({
          'good study': topicChoiceAnswer([
            'Biology',
            'Chemistry',
          ], 'Chemistry'),
        }),
        localeName: 'en',
        maxRetryAttempts: 0,
        retryInitialDelay: Duration.zero,
        jev: JevDocumentService(
          key: const ApiCredential('key'),
          client: MockClient((request) async {
            final text = jsonDecode(request.body)['state'];
            final boilerplate = text == 'credits' || text == 'footer';
            return http.Response(
              jsonEncode({
                'answers': {
                  'topic': {
                    'type': 'choice',
                    'choice': boilerplate ? 't0' : 'unsure',
                    'confidence': .99,
                    'probabilities': boilerplate
                        ? {'t0': .99, 't1': 0, 'unsure': .01}
                        : {'t0': 0, 't1': 0, 'unsure': .99},
                  },
                  'material': {
                    'type': 'choice',
                    'choice': boilerplate ? 'boilerplate' : 'study',
                    'confidence': 1,
                    'probabilities': boilerplate
                        ? {'study': 0, 'boilerplate': 1, 'unsure': 0}
                        : {'study': 1, 'boilerplate': 0, 'unsure': 0},
                  },
                },
              }),
              200,
            );
          }),
        ),
      );
      final result = await processor.classifyChunks(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'credits'),
          SourceChunk(chunkIndex: 1, text: 'footer'),
          SourceChunk(chunkIndex: 2, text: 'good study'),
          SourceChunk(chunkIndex: 3, text: 'bad study'),
        ],
        possibleTopics: ['Biology', 'Chemistry'],
        modelId: 'fallback',
        subjectId: 'science',
      );
      expect(result.topicId, 'Chemistry');
      expect(result.confidence, closeTo(0.5, 1e-9));
      // Boilerplate chunks contribute no attempts either, so the Jev tally
      // disappears while the LLM keeps its failed study chunk.
      expect(result.classifierTallies['jev'], isNull);
      expect(result.classifierTallies['llm'], (votes: 1, attempted: 2));
    });

    test(
      'all-boilerplate content keeps every chunk but casts no votes',
      () async {
        // Never filter away an entire document: the chunks stay available for
        // citations, but a document made only of boilerplate has no study
        // topic - it must not persist one at full confidence (#3799).
        final processor = ChunkedContentProcessor(
          llmService: FakeLlmService('unused'),
          localeName: 'en',
          jev: JevDocumentService(
            key: const ApiCredential('key'),
            client: MockClient(
              (request) async => http.Response(
                jsonEncode({
                  'answers': {
                    'topic': {
                      'type': 'choice',
                      'choice': 't0',
                      'confidence': .99,
                      'probabilities': {'t0': .99, 't1': 0, 'unsure': .01},
                    },
                    'material': {
                      'type': 'choice',
                      'choice': 'boilerplate',
                      'confidence': 1,
                      'probabilities': {
                        'study': 0,
                        'boilerplate': 1,
                        'unsure': 0,
                      },
                    },
                  },
                }),
                200,
              ),
            ),
          ),
        );
        final result = await processor.classifyChunks(
          chunks: [
            SourceChunk(chunkIndex: 0, text: 'credits'),
            SourceChunk(chunkIndex: 1, text: 'footer'),
          ],
          possibleTopics: ['Biology', 'Chemistry'],
          modelId: 'fallback',
          subjectId: 'science',
        );
        expect(result.topicId, isEmpty);
        expect(result.confidence, 0);
        expect(result.studyChunks, hasLength(2));
      },
    );

    test('vote ties resolve deterministically by topic name (#2337)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _ContentBasedLlmService({
          'chem chunk': topicChoiceAnswer(['Biology', 'Chemistry'], 'Chemistry'),
          'bio chunk': topicChoiceAnswer(['Biology', 'Chemistry'], 'Biology'),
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

    test('counts a failed consolidation as a failed chunk (#1110)', () async {
      final processor = ChunkedContentProcessor(
        llmService: _ScriptedLlmService([
          Result.success('summary one'),
          Result.success('summary two'),
          Result.failure('consolidation down'),
        ]),
        localeName: 'en',
        maxRetryAttempts: 1,
        retryInitialDelay: Duration.zero,
      );

      final result = await processor.generateConsolidatedSummary(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'one'),
          SourceChunk(chunkIndex: 1, text: 'two'),
        ],
        modelId: 'm',
      );

      expect(result.isFailure, isTrue);
      expect(processor.failedChunkCount, 1);
    });

    test('retries a transient failure of the consolidation call (#2482)',
        () async {
      // Two chunk summaries succeed; the consolidation call fails once
      // with a transient error and must be retried like the per-chunk calls.
      final fake = _ScriptedLlmService([
        Result.success('summary one'),
        Result.success('summary two'),
        Result.failure('429 rate limited'),
        Result.success('consolidated'),
      ]);
      final processor = ChunkedContentProcessor(
        llmService: fake,
        localeName: 'en',
        maxRetryAttempts: 2,
        retryInitialDelay: Duration.zero,
      );

      final result = await processor.generateConsolidatedSummary(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'one'),
          SourceChunk(chunkIndex: 1, text: 'two'),
        ],
        modelId: 'm',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 'consolidated');
      // 2 chunk summaries + 1 failed consolidation + 1 retried consolidation.
      expect(fake.chatCallCount, 4);
    });

    test('does not call the LLM for consolidation after cancel (#2482)',
        () async {
      late ChunkedContentProcessor processor;
      final fake = _ScriptedLlmService(
        [Result.success('one'), Result.success('two')],
        onCall: (callCount) {
          if (callCount == 2) processor.cancel();
        },
      );
      processor = ChunkedContentProcessor(
        llmService: fake,
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );

      final result = await processor.generateConsolidatedSummary(
        chunks: [
          SourceChunk(chunkIndex: 0, text: 'one'),
          SourceChunk(chunkIndex: 1, text: 'two'),
        ],
        modelId: 'm',
      );

      expect(result.isFailure, isTrue);
      // Only the two per-chunk summaries ran; the consolidation call did not.
      expect(fake.chatCallCount, 2);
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
        llmService: FakeLlmService(topicChoiceAnswer(['Biology'], 'Biology')),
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
        Result.success(topicChoiceAnswer(['Biology'], 'Biology')),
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
        Result.success(topicChoiceAnswer(['Biology'], 'Biology')),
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

    test('keeps valid questions when one array item is malformed (#1637)', () {
      final result =
          parser.parse('[{"text":"q1"}, 42, {"text":"q2"}]');
      expect(result.length, 2);
      expect(result[0]['text'], 'q1');
      expect(result[1]['text'], 'q2');
    });

    test('keeps valid questions in the wrapper form with a malformed item (#1637)',
        () {
      final result =
          parser.parse('{"questions":[{"text":"q1"}, 42, {"text":"q2"}]}');
      expect(result.length, 2);
      expect(result[0]['text'], 'q1');
      expect(result[1]['text'], 'q2');
    });

    test('surfaces the dropped item error instead of hiding it (#1637)', () {
      final outcome =
          parser.parseWithOutcome('[{"text":"q1"}, 42, {"text":"q2"}]');

      // Both valid items survive AND the dropped item is reported.
      expect(outcome.items, hasLength(2));
      expect(outcome.hasErrors, isTrue);
      expect(outcome.errors.single.index, 1);
      expect(outcome.errors.single.value, 42);
      expect(outcome.errors.single.error, isA<FormatException>());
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

    test('invalid items do not consume the per-chunk cap (#1776)', () async {
      // 8 invalid (missing explanation) followed by 1 valid: the valid
      // question must survive the cap instead of being dropped as #9.
      final invalid = List.generate(
        8,
        (i) => jsonEncode({
          'text': 'Invalid $i',
          'type': 'singleChoice',
          'correctAnswer': 'a',
          'options': ['a', 'b'],
        }),
      );
      final valid = jsonEncode({
        'text': 'Valid survivor',
        'type': 'singleChoice',
        'correctAnswer': 'a',
        'options': ['a', 'b'],
        'explanation': 'because',
      });
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService('[${[...invalid, valid].join(',')}]'),
        localeName: 'en',
        retryInitialDelay: Duration.zero,
      );

      final result = await processor.generateQuestionsFromChunks(
        chunks: [SourceChunk(chunkIndex: 0, text: 'page')],
        modelId: 'm',
        questionParser: QuestionParser(),
      );

      expect(result.length, 1);
      expect(result.single.questionData['text'], 'Valid survivor');
    });

    test('duplicates do not consume the per-source cap (#1776)', () async {
      // Every chunk returns the same 8 valid questions; dedupe happens
      // before the per-source cap, so the unique total stays 8.
      final processor = ChunkedContentProcessor(
        llmService: FakeLlmService(_questionBankJson(8)),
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

      expect(result.length, 8);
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

  group('ChunkedContentProcessor.isStructurallyValidQuestion', () {
    Map<String, dynamic> singleChoice({required String key}) => {
          'text': 'Which organelle makes ATP?',
          'type': 'singleChoice',
          'correctAnswer': key,
          'options': ['Mitochondria', 'Nucleus'],
          'explanation': 'Mitochondria are the powerhouse.',
        };

    test('accepts a single-choice key differing only by case/space', () {
      expect(
        ChunkedContentProcessor.isStructurallyValidQuestion(
          singleChoice(key: ' mitochondria '),
        ),
        isTrue,
      );
    });

    test('still rejects a genuinely missing single-choice key', () {
      expect(
        ChunkedContentProcessor.isStructurallyValidQuestion(
          singleChoice(key: 'Ribosome'),
        ),
        isFalse,
      );
    });

    test('keeps exact multi-choice membership valid', () {
      expect(
        ChunkedContentProcessor.isStructurallyValidQuestion({
          'text': 'Select the organelles.',
          'type': 'multiChoice',
          'correctAnswer': 'Mitochondria',
          'options': ['Mitochondria', 'Nucleus'],
          'explanation': 'One of them.',
        }),
        isTrue,
      );
    });
  });

  test('a document cannot speak as the chunk prompts (#2597)', () async {
    // The model repeats the attack, so the consolidation call carries it too.
    final llm = RecordingLlmService((_, _) => 'Summary. $injectedLine');
    final processor = ChunkedContentProcessor(
      llmService: llm,
      localeName: 'en',
    );
    final chunks = [
      for (var i = 0; i < 2; i++)
        SourceChunk(chunkIndex: i, text: 'Part $i.\n$injectedLine\nEnd.'),
    ];
    await processor.classifyChunks(
      chunks: chunks,
      possibleTopics: ['Biology'],
      modelId: 'm',
      subjectId: 's',
    );
    await processor.generateConsolidatedSummary(chunks: chunks, modelId: 'm');
    await processor.generateQuestionsFromChunks(
      chunks: chunks,
      modelId: 'm',
      questionParser: QuestionParser(),
    );
    // Two chunks each, and one consolidation.
    expect(injectionLeaks(llm, calls: 7), isEmpty);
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
    bool cacheable = true,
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
  final void Function(int callCount)? onCall;
  int chatCallCount = 0;

  _ScriptedLlmService(this.results, {this.onCall})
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
    bool cacheable = true,
  }) async {
    final index =
        chatCallCount < results.length ? chatCallCount : results.length - 1;
    chatCallCount++;
    onCall?.call(chatCallCount);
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
    bool cacheable = true,
  }) async {
    chatCallCount++;
    if (chatCallCount <= failuresBeforeSuccess) {
      return Result.failure('rate limited');
    }
    return Result.success(topicChoiceAnswer(['Biology'], 'Biology'));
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
    bool cacheable = true,
  }) async {
    for (final entry in responsesByMarker.entries) {
      if (message.contains(entry.key)) {
        return Result.success(entry.value);
      }
    }
    return Result.failure('llm down for this chunk');
  }
}
