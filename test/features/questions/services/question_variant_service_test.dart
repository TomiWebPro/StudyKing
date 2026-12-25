import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/services/question_variant_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';

/// In-memory fake of [QuestionRepository] that bypasses Hive.
class FakeQuestionRepository extends QuestionRepository {
  final Map<String, Question> store = {};
  final List<Question> created = [];
  final List<String> savedSourceIds = [];
  final List<String> deletedIds = [];
  final List<String> linkCalls = [];
  final List<String> linkedVariantIds = [];

  FakeQuestionRepository() : super();

  @override
  Future<Result<void>> create(Question question) async {
    store[question.id] = question;
    created.add(question);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    store.remove(key);
    deletedIds.add(key);
    return Result.success(null);
  }

  @override
  Future<Result<Question?>> get(String key) async {
    return Result.success(store[key]);
  }

  @override
  Future<Result<void>> save(String key, Question item) async {
    store[key] = item;
    savedSourceIds.add(key);
    return Result.success(null);
  }

  @override
  Future<Result<Question>> addVariantLinks(
    String sourceId, {
    required List<String> variantIds,
    String? groupId,
  }) async {
    linkCalls.add(sourceId);
    linkedVariantIds.addAll(variantIds);
    final source = store[sourceId];
    if (source == null) return Result.failure('Question_not_found: $sourceId');
    final merged = <String>[...source.variantIds];
    for (final id in variantIds) {
      if (id != sourceId && !merged.contains(id)) merged.add(id);
    }
    final updated = source.copyWith(
      variantIds: merged,
      variantGroupId: source.variantGroupId.isNotEmpty
          ? source.variantGroupId
          : (groupId ?? ''),
    );
    store[sourceId] = updated;
    return Result.success(updated);
  }

  @override
  Future<Result<List<Question>>> getByVariantGroupId(String groupId) async {
    if (groupId.isEmpty) return Result.success(const []);
    return Result.success(
      store.values.where((q) => q.variantGroupId == groupId).toList(),
    );
  }

  @override
  Future<Result<List<Question>>> getVariantFamily(String questionId) async {
    final base = store[questionId];
    if (base == null) return Result.failure('Question_not_found: $questionId');
    final family = store.values.where((q) {
      if (q.id == questionId) return true;
      if (base.variantGroupId.isNotEmpty &&
          q.variantGroupId == base.variantGroupId) {
        return true;
      }
      return q.variantIds.contains(questionId) ||
          base.variantIds.contains(q.id);
    }).toList();
    return Result.success(family);
  }
}

/// Hand-written fake of [LlmService] that returns queued responses.
class FakeLlmService extends LlmService {
  final List<Result<String>> queuedResponses;
  int callCount = 0;
  final List<String> requestedMessages = [];
  final List<String> requestedFeatures = [];

  FakeLlmService({this.queuedResponses = const []})
    : super(
        config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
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
    requestedMessages.add(message);
    requestedFeatures.add(feature);
    final response = queuedResponses[callCount];
    callCount++;
    return response;
  }
}

/// Hand-written fake of [QuestionRepository] whose source-link save fails
/// while variant creation succeeds, used to verify the source-link failure
/// is surfaced instead of masked as success.
class FailingSourceSaveRepository extends FakeQuestionRepository {
  @override
  Future<Result<Question>> addVariantLinks(
    String sourceId, {
    required List<String> variantIds,
    String? groupId,
  }) async {
    return Result.failure('Source save failed');
  }
}

/// Hand-written fake of [QuestionRepository] whose reads fail with a
/// [Result.failure] (e.g. Hive box error), used to verify a variant read
/// failure is surfaced instead of masked as success-with-original (#2771).
class FailingGetRepository extends FakeQuestionRepository {
  @override
  Future<Result<Question?>> get(String key) async {
    return Result.failure('Variant read failed: $key');
  }
}

/// Deterministic [Random] that always picks the last index, so retry
/// selection from a cross-linked variant resolves to its last sibling.
class _LastRandom implements Random {
  @override
  int nextInt(int max) => max - 1;

  @override
  double nextDouble() => 0.0;

  @override
  bool nextBool() => false;
}

/// Hand-written fake of [QuestionRepository] whose storage methods throw,
/// used to exercise the service's caught-and-handled error paths.
class ThrowingQuestionRepository extends QuestionRepository {
  ThrowingQuestionRepository() : super();

  @override
  Future<Result<void>> create(Question question) async {
    throw StateError('create failed');
  }

  @override
  Future<Result<Question?>> get(String key) async {
    throw StateError('get failed');
  }

  @override
  Future<Result<void>> save(String key, Question item) async {
    throw StateError('save failed');
  }

  @override
  Future<Result<List<Question>>> getByVariantGroupId(String groupId) async {
    throw StateError('getByVariantGroupId failed');
  }

  @override
  Future<Result<List<Question>>> getVariantFamily(String questionId) async {
    throw StateError('getVariantFamily failed');
  }
}

/// Hand-written fake of [LlmService] that holds the chat call open until
/// [gate] completes, so two service calls can overlap deterministically.
class GatedLlmService extends LlmService {
  final Completer<void> gate = Completer<void>();
  final String response;
  int callCount = 0;

  GatedLlmService({required this.response})
    : super(
        config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: 'k',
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
    callCount++;
    await gate.future;
    return Result.success(response);
  }
}

/// Hand-written fake that simulates a second writer linking a variant to the
/// source while a generation is in flight (after the pre-LLM snapshot but
/// before the final source save), used to prove the source update merges
/// instead of overwriting (#2892).
class InterleavingQuestionRepository extends FakeQuestionRepository {
  final String sourceId;
  final String externalVariantId;
  bool _interleaved = false;

  InterleavingQuestionRepository({
    required this.sourceId,
    required this.externalVariantId,
  });

  @override
  Future<Result<void>> create(Question question) async {
    final result = await super.create(question);
    if (!_interleaved) {
      _interleaved = true;
      final current = store[sourceId];
      if (current != null) {
        store[sourceId] = current.copyWith(
          variantGroupId: 'vq-external',
          variantIds: [...current.variantIds, externalVariantId],
        );
      }
    }
    return result;
  }
}

/// Hand-written fake of [QuestionRepository] that deletes the source question
/// while the LLM round is running - the real race is the student deleting the
/// question from the bank during variant generation. The post-LLM re-read then
/// answers `success(null)` exactly like the Hive-backed repository (#3441).
class DeletingSourceRepository extends FakeQuestionRepository {
  final String sourceId;

  DeletingSourceRepository({required this.sourceId});

  @override
  Future<Result<void>> create(Question question) async {
    final result = await super.create(question);
    store.remove(sourceId);
    return result;
  }
}

Question buildSourceQuestion({
  String id = 'q1',
  QuestionType type = QuestionType.singleChoice,
  List<String> options = const ['4', '5', '6', '7'],
}) {
  return Question(
    id: id,
    text: 'What is 2 + 3?',
    type: type,
    difficulty: 1,
    subjectId: 'math',
    topicId: 'arithmetic',
    options: options,
    markscheme: Markscheme(
      questionId: id,
      correctAnswer: '5',
      explanation: '2 + 3 = 5',
    ),
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

/// Seeds [source] into [repo] and starts a generation.
///
/// In production the source question exists in storage while variants are
/// generated; a fake that answers `get` with `success(null)` models a
/// deletion instead (#3441). Tests that are not about deletion use this
/// helper so the real pre-condition holds.
Future<Result<List<Question>>> generateForExistingSource(
  QuestionVariantService service,
  FakeQuestionRepository repo,
  Question source, {
  int count = 3,
}) {
  repo.store[source.id] = source;
  return service.generateVariants(source, count: count);
}

/// Builds a source question and seeds it in [repo]'s store, mirroring the
/// production invariant that generateVariants is called for a persisted
/// question (the repository's atomic link reads it back from the box).
Question seededSource(FakeQuestionRepository repo, {String id = 'q1'}) {
  final source = buildSourceQuestion(id: id);
  repo.store[source.id] = source;
  return source;
}

const String validVariantJson = '''
[
  {
    "text": "What is 3 + 4?",
    "options": ["6", "7", "8", "9"],
    "correctAnswer": "7",
    "explanation": "3 + 4 = 7"
  },
  {
    "text": "What is 5 + 1?",
    "options": ["5", "6", "7", "8"],
    "correctAnswer": "6",
    "explanation": "5 + 1 = 6"
  }
]
''';

void main() {
  group('QuestionVariantService.generateVariants', () {
    test('returns failure when no model is selected', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService();
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: '',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
      );

      expect(result.isFailure, isTrue);
      expect(llm.callCount, 0);
    });

    test('returns failure when LLM call fails', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.failure('network error')],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('network error'));
    });

    test('returns failure when LLM returns unparseable JSON', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success('not json at all')],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
      );

      expect(result.isFailure, isTrue);
    });

    test(
      'keeps every variant when trailing prose contains another [...]',
      () async {
        final repo = FakeQuestionRepository();
        final source = seededSource(repo);
        final llm = FakeLlmService(
          queuedResponses: [
            Result.success(
              '$validVariantJson\nNote: option [B] is the distractor.',
            ),
          ],
        );
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        final result = await service.generateVariants(source, count: 2);

        expect(result.isSuccess, isTrue);
        expect(result.data!.length, 2);
      },
    );

    test('skips a non-map element but keeps the remaining variants', () async {
      final mixedJson = jsonEncode([
        {
          'text': 'What is 3 + 4?',
          'options': ['6', '7', '8', '9'],
          'correctAnswer': '7',
        },
        42,
        'not a variant',
        {
          'text': 'What is 5 + 1?',
          'options': ['5', '6', '7', '8'],
          'correctAnswer': '6',
        },
      ]);
      final repo = FakeQuestionRepository();
      final source = seededSource(repo);
      final llm = FakeLlmService(queuedResponses: [Result.success(mixedJson)]);
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await service.generateVariants(source, count: 2);

      expect(result.isSuccess, isTrue);
      expect(result.data!.length, 2);
      expect(repo.created.length, 2);
    });

    test('returns failure for an empty variant array', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(queuedResponses: [Result.success('[]')]);
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await service.generateVariants(buildSourceQuestion());

      expect(result.isFailure, isTrue);
      expect(result.error, contains('no object entries'));
    });

    test('persists variants and links them via variantIds', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final source = seededSource(repo);
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        source,
        count: 2,
      );

      expect(result.isSuccess, isTrue);
      final variants = result.data!;
      expect(variants.length, 2);

      // Each variant is stored and cross-linked to source + siblings.
      for (final v in variants) {
        expect(repo.store.containsKey(v.id), isTrue);
        expect(v.variantIds, contains(source.id));
      }
      // Source variantIds updated to include both new variants.
      expect(repo.store[source.id]!.variantIds, contains(variants[0].id));
      expect(repo.store[source.id]!.variantIds, contains(variants[1].id));
      // Source preserved.
      expect(repo.store[source.id]!.text, source.text);
    });

    test(
      'variants preserve concept fields (type, difficulty, subject, topic)',
      () async {
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(
          queuedResponses: [Result.success(validVariantJson)],
        );
        final source = seededSource(repo);
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        final result = await generateForExistingSource(
          service,
          repo,
          source,
          count: 2,
        );

        for (final v in result.data!) {
          expect(v.type, source.type);
          expect(v.difficulty, source.difficulty);
          expect(v.subjectId, source.subjectId);
          expect(v.topicId, source.topicId);
          expect(v.markscheme, isNotNull);
        }
      },
    );

    test('persists acceptableAnswers from the LLM payload (#2093)', () async {
      const json = '''
[
  {
    "text": "What is 4 + 3?",
    "options": [],
    "correctAnswer": "7",
    "acceptableAnswers": ["seven", " 7 ", ""],
    "explanation": "4 + 3 = 7"
  }
]
''';
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(type: QuestionType.typedAnswer, options: const []),
        count: 1,
      );

      expect(result.isSuccess, isTrue);
      // Trimmed and non-empty; the blank entry is dropped.
      expect(result.data!.single.markscheme!.acceptableAnswers, ['seven', '7']);
    });

    test(
      'keeps steps from the LLM payload for a stepByStep variant (#2093)',
      () async {
        const json = '''
[
  {
    "text": "Solve 3x = 12",
    "options": [],
    "correctAnswer": "x = 4",
    "steps": [
      {"stepNumber": "1", "requiredAnswer": "3x = 12", "points": 1, "description": "Write the equation"},
      {"stepNumber": "2", "requiredAnswer": "x = 4", "points": 2}
    ],
    "explanation": "Divide both sides by 3"
  }
]
''';
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        final result = await generateForExistingSource(
          service,
          repo,
          buildSourceQuestion(type: QuestionType.stepByStep, options: const []),
          count: 1,
        );

        expect(result.isSuccess, isTrue);
        final markscheme = result.data!.single.markscheme!;
        expect(markscheme.steps, hasLength(2));
        expect(markscheme.steps.first.requiredAnswer, '3x = 12');
        expect(markscheme.steps.last.points, 2);
      },
    );

    test('skips a stepByStep variant without steps instead of persisting an '
        'ungradable question (#2093)', () async {
      const json = '''
[
  {
    "text": "Solve 2x = 8",
    "options": [],
    "correctAnswer": "x = 4",
    "steps": [],
    "explanation": "Divide both sides by 2"
  }
]
''';
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(type: QuestionType.stepByStep, options: const []),
        count: 1,
      );

      // Nothing persisted: an empty-steps stepByStep variant would accept any
      // answer as correct (steps.every on an empty list is vacuously true).
      expect(result.isFailure, isTrue);
      expect(repo.created, isEmpty);
    });

    test(
      'skips variants with empty or malformed fields, persists valid ones',
      () async {
        const mixedJson = '''
[
  {
    "text": "What is 3 + 4?",
    "options": ["6", "7", "8", "9"],
    "correctAnswer": "7",
    "explanation": "3 + 4 = 7"
  },
  {
    "text": "Ungradable variant",
    "options": ["1", "2"],
    "correctAnswer": "",
    "explanation": "empty answer"
  },
  {
    "text": "Malformed options variant",
    "options": "not-a-list",
    "correctAnswer": "x"
  },
  {
    "text": "Missing options variant",
    "correctAnswer": "y"
  }
]
''';
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(
          queuedResponses: [Result.success(mixedJson)],
        );
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        final result = await generateForExistingSource(
          service,
          repo,
          buildSourceQuestion(),
          count: 4,
        );

        expect(result.isSuccess, isTrue);
        // Only the fully valid variant is persisted; the empty-answer,
        // non-list-options, and options-less choice variants are skipped.
        expect(result.data!.length, 1);
        expect(repo.created.length, 1);
        expect(result.data!.first.markscheme!.correctAnswer, '7');
      },
    );

    test('returns failure when every variant is invalid', () async {
      const allInvalidJson = '''
[
  {"text": "No answer", "options": ["1"], "correctAnswer": ""},
  {"text": "Bad options", "options": 42, "correctAnswer": "x"}
]
''';
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success(allInvalidJson)],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
        count: 2,
      );

      expect(result.isFailure, isTrue);
      expect(repo.created, isEmpty);
    });

    group('choice correctAnswer matching (#871)', () {
      test(
        'remaps a case-different correctAnswer to the matching option',
        () async {
          const json = '''
[
  {
    "text": "What is 3 + 4 in words?",
    "options": ["Six", "Seven", "Eight"],
    "correctAnswer": "seven",
    "explanation": "3 + 4 = 7"
  }
]
''';
          final repo = FakeQuestionRepository();
          final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
          final service = QuestionVariantService(
            questionRepo: repo,
            llmService: llm,
            modelId: 'model-x',
          );

          final result = await generateForExistingSource(
            service,
            repo,
            buildSourceQuestion(),
            count: 1,
          );

          expect(result.isSuccess, isTrue);
          final variant = result.data!.single;
          // Persisted correctAnswer is the canonical option text and matches
          // exactly one option.
          expect(variant.markscheme!.correctAnswer, 'Seven');
          expect(
            variant.options
                .where((o) => o == variant.markscheme!.correctAnswer)
                .length,
            1,
          );
        },
      );

      test(
        'remaps a whitespace/case-different correctAnswer to the option',
        () async {
          const json = '''
[
  {
    "text": "What is 3 + 4?",
    "options": ["6", "7", "8"],
    "correctAnswer": "  7 ",
    "explanation": "3 + 4 = 7"
  }
]
''';
          final repo = FakeQuestionRepository();
          final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
          final service = QuestionVariantService(
            questionRepo: repo,
            llmService: llm,
            modelId: 'model-x',
          );

          final result = await generateForExistingSource(
            service,
            repo,
            buildSourceQuestion(),
            count: 1,
          );

          expect(result.isSuccess, isTrue);
          expect(result.data!.single.markscheme!.correctAnswer, '7');
          expect(
            result.data!.single.options,
            contains(result.data!.single.markscheme!.correctAnswer),
          );
        },
      );

      test(
        'skips a paraphrased correctAnswer that matches no option',
        () async {
          const json = '''
[
  {
    "text": "What is 3 + 4?",
    "options": ["6", "7", "8"],
    "correctAnswer": "7",
    "explanation": "matching variant"
  },
  {
    "text": "What is 3 + 4 in words?",
    "options": ["6", "7", "8"],
    "correctAnswer": "seven",
    "explanation": "paraphrase matches no option"
  }
]
''';
          final repo = FakeQuestionRepository();
          final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
          final service = QuestionVariantService(
            questionRepo: repo,
            llmService: llm,
            modelId: 'model-x',
          );

          final result = await generateForExistingSource(
            service,
            repo,
            buildSourceQuestion(),
            count: 2,
          );

          expect(result.isSuccess, isTrue);
          expect(result.data!.length, 1);
          expect(repo.created.length, 1);
          expect(result.data!.single.markscheme!.correctAnswer, '7');
          expect(
            result.data!.single.options,
            contains(result.data!.single.markscheme!.correctAnswer),
          );
        },
      );

      test(
        'returns failure when every choice correctAnswer is unmatched',
        () async {
          const json = '''
[
  {
    "text": "What is 4 + 5?",
    "options": ["8", "9", "10"],
    "correctAnswer": "nine",
    "explanation": "word form matches no option"
  }
]
''';
          final repo = FakeQuestionRepository();
          final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
          final service = QuestionVariantService(
            questionRepo: repo,
            llmService: llm,
            modelId: 'model-x',
          );

          final result = await generateForExistingSource(
            service,
            repo,
            buildSourceQuestion(),
            count: 1,
          );

          expect(result.isFailure, isTrue);
          expect(repo.created, isEmpty);
        },
      );

      test('multi-choice remaps each answer to its canonical option', () async {
        const json = '''
[
  {
    "text": "Which letters are vowels?",
    "options": ["Alpha", "Beta", "Gamma"],
    "correctAnswer": "beta, ALPHA",
    "explanation": "Alpha and Beta"
  }
]
''';
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );
        final source = seededSource(
          repo,
        ).copyWith(type: QuestionType.multiChoice);

        final result = await generateForExistingSource(
          service,
          repo,
          source,
          count: 1,
        );

        expect(result.isSuccess, isTrue);
        final variant = result.data!.single;
        expect(variant.markscheme!.correctAnswer, 'Beta,Alpha');
        for (final piece in variant.markscheme!.correctAnswer.split(',')) {
          expect(variant.options.where((o) => o == piece).length, 1);
        }
      });

      test(
        'multi-choice variant with an unmatched answer is skipped',
        () async {
          const json = '''
[
  {
    "text": "Which letters are vowels?",
    "options": ["Alpha", "Beta", "Gamma"],
    "correctAnswer": "Alpha,Delta",
    "explanation": "Delta is not an option"
  }
]
''';
          final repo = FakeQuestionRepository();
          final llm = FakeLlmService(queuedResponses: [Result.success(json)]);
          final service = QuestionVariantService(
            questionRepo: repo,
            llmService: llm,
            modelId: 'model-x',
          );
          final source = seededSource(
            repo,
          ).copyWith(type: QuestionType.multiChoice);

          final result = await generateForExistingSource(
            service,
            repo,
            source,
            count: 1,
          );

          expect(result.isFailure, isTrue);
          expect(repo.created, isEmpty);
        },
      );
    });

    test('surfaces source-link save failure instead of success', () async {
      final repo = FailingSourceSaveRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
        count: 2,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Source save failed'));
    });

    test('rolls back persisted variants when the source save fails', () async {
      final repo = FailingSourceSaveRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await service.generateVariants(
        buildSourceQuestion(),
        count: 2,
      );

      expect(result.isFailure, isTrue);
      // No variant may survive unlinked from the source question: every
      // created row is deleted again and the store holds no orphans.
      expect(repo.created, isNotEmpty);
      expect(repo.deletedIds, unorderedEquals(repo.created.map((q) => q.id)));
      expect(repo.store, isEmpty);
    });

    test('updates the source link exactly once per generation', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
        count: 2,
      );

      expect(result.isSuccess, isTrue);
      // One atomic union for the whole generation, not one save per variant.
      expect(repo.linkCalls.length, 1);
      expect(repo.linkedVariantIds.length, 2);
    });

    test(
      'two overlapping generations leave the source linked to all variants',
      () async {
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(
          queuedResponses: [
            Result.success(validVariantJson),
            Result.success(validVariantJson),
          ],
        );
        final source = seededSource(repo);
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        final results = await Future.wait([
          service.generateVariants(source, count: 2),
          service.generateVariants(source, count: 2),
        ]);

        expect(results.every((r) => r.isSuccess), isTrue);
        final allIds = results.expand((r) => r.data!).map((v) => v.id).toSet();
        expect(allIds, hasLength(2));
        expect(repo.store[source.id]!.variantIds, containsAll(allIds));
        // Every link goes through the repository's atomic union; the service
        // never saves the source from its stale snapshot (variant relinks save
        // under their own ids).
        expect(repo.savedSourceIds, isNot(contains(source.id)));
        // The in-flight guard collapses the overlap into one generation.
        expect(repo.linkCalls, hasLength(1));
      },
    );

    test(
      'generated variants are cross-linked to later siblings (#2767)',
      () async {
        const threeVariantJson = '''
[
  {
    "text": "What is 3 + 4?",
    "options": ["6", "7", "8", "9"],
    "correctAnswer": "7",
    "explanation": "3 + 4 = 7"
  },
  {
    "text": "What is 5 + 1?",
    "options": ["5", "6", "7", "8"],
    "correctAnswer": "6",
    "explanation": "5 + 1 = 6"
  },
  {
    "text": "What is 9 - 2?",
    "options": ["6", "7", "8", "9"],
    "correctAnswer": "7",
    "explanation": "9 - 2 = 7"
  }
]
''';
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(
          queuedResponses: [Result.success(threeVariantJson)],
        );
        final source = seededSource(repo);
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        final result = await generateForExistingSource(
          service,
          repo,
          source,
          count: 3,
        );

        expect(result.isSuccess, isTrue);
        final variants = result.data!;
        expect(variants, hasLength(3));
        final ids = variants.map((v) => v.id).toList();
        for (final v in variants) {
          final others = ids.where((id) => id != v.id);
          // Returned objects and persisted records both list every sibling.
          expect(v.variantIds, containsAll(others));
          expect(v.variantIds, contains(source.id));
          expect(v.variantIds, isNot(contains(v.id)));
          expect(repo.store[v.id]!.variantIds, containsAll(others));
          expect(repo.store[v.id]!.variantIds, contains(source.id));
        }
        // A retry from variant 1 can select variant 3 (last sibling).
        final retryService = QuestionVariantService(
          questionRepo: repo,
          llmService: FakeLlmService(),
          modelId: 'model-x',
          random: _LastRandom(),
        );
        final retry = await retryService.selectVariantForRetry(
          repo.store[ids[0]]!,
        );
        expect(retry.isSuccess, isTrue);
        expect(retry.data!.id, ids[2]);
      },
    );

    test(
      'concurrent generations for one source run exactly once (#2770, #2892)',
      () async {
        final repo = FakeQuestionRepository();
        final llm = GatedLlmService(response: validVariantJson);
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );
        final source = seededSource(repo);

        // Both calls overlap while the single LLM call is held open.
        final first = generateForExistingSource(
          service,
          repo,
          source,
          count: 2,
        );
        final second = generateForExistingSource(
          service,
          repo,
          source,
          count: 2,
        );
        llm.gate.complete();
        final results = await Future.wait([first, second]);

        // One LLM call, one variant family, both callers get the same result.
        expect(llm.callCount, 1);
        expect(results[0].isSuccess, isTrue);
        expect(results[1].isSuccess, isTrue);
        expect(identical(results[0], results[1]), isTrue);
        expect(repo.created, hasLength(2));
        final generatedIds = results[0].data!.map((v) => v.id).toSet();
        final savedSource = repo.store['q1']!;
        expect(
          savedSource.variantIds.toSet().length,
          savedSource.variantIds.length,
        );
        expect(savedSource.variantIds, containsAll(generatedIds));
      },
    );

    test('guard is released once a generation finishes', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [
          Result.success(validVariantJson),
          Result.success(validVariantJson),
        ],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final first = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
        count: 2,
      );
      final second = await generateForExistingSource(
        service,
        repo,
        buildSourceQuestion(),
        count: 2,
      );

      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      expect(llm.callCount, 2);
    });

    test('merges into a concurrently updated source instead of overwriting it '
        '(#2892)', () async {
      final repo = InterleavingQuestionRepository(
        sourceId: 'q1',
        externalVariantId: 'qv-external',
      );
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );
      final source = buildSourceQuestion();
      await repo.create(source);

      final result = await service.generateVariants(source, count: 2);

      expect(result.isSuccess, isTrue);
      final saved = repo.store['q1']!;
      // The concurrent writer's ids and group id survive the final save.
      expect(saved.variantGroupId, 'vq-external');
      expect(saved.variantIds, contains('qv-external'));
      expect(saved.variantIds, containsAll(result.data!.map((v) => v.id)));
      expect(saved.variantIds.toSet().length, saved.variantIds.length);
    });

    test('keeps the whole variant family in one group after a concurrent '
        'source update (#3417)', () async {
      final repo = InterleavingQuestionRepository(
        sourceId: 'q1',
        externalVariantId: 'qv-external',
      );
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );
      final source = buildSourceQuestion();
      await repo.create(source);

      final result = await service.generateVariants(source, count: 2);

      expect(result.isSuccess, isTrue);
      expect(result.data, isNotEmpty);
      final savedSource = repo.store['q1']!;
      expect(savedSource.variantGroupId, isNotEmpty);
      for (final variant in result.data!) {
        expect(
          repo.store[variant.id]!.variantGroupId,
          savedSource.variantGroupId,
          reason: 'family member ${variant.id} must share the family group',
        );
      }
    });

    test(
      'does not resurrect a source deleted during generation (#3441)',
      () async {
        final repo = DeletingSourceRepository(sourceId: 'q1');
        final llm = FakeLlmService(
          queuedResponses: [Result.success(validVariantJson)],
        );
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );
        final source = buildSourceQuestion();
        repo.store[source.id] = source;

        final result = await service.generateVariants(source, count: 2);

        // Deletion wins: no failure-masked success and no stale-snapshot save.
        expect(result.isFailure, isTrue);
        expect(result.error, contains('deleted'));
        expect(repo.store.containsKey('q1'), isFalse);
        expect(repo.savedSourceIds, isNot(contains('q1')));
        // Variants were still generated; only the source link-back is skipped.
        expect(repo.created, hasLength(2));
      },
    );
  });

  group('QuestionVariantService.selectVariantForRetry', () {
    test('returns the original question when it has no variants', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService();
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await service.selectVariantForRetry(buildSourceQuestion());

      expect(result.isSuccess, isTrue);
      expect(result.data!.id, 'q1');
    });

    test('returns a linked variant when available', () async {
      final repo = FakeQuestionRepository();
      final variant = buildSourceQuestion(
        id: 'v1',
      ).copyWith(text: 'What is 3 + 4?');
      repo.store[variant.id] = variant;
      final source = buildSourceQuestion().copyWith(variantIds: ['v1']);

      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: FakeLlmService(),
        modelId: 'model-x',
      );

      final result = await service.selectVariantForRetry(source);

      expect(result.isSuccess, isTrue);
      expect(result.data!.id, 'v1');
    });

    test('excludes the variant already attempted', () async {
      final repo = FakeQuestionRepository();
      final v1 = buildSourceQuestion(id: 'v1');
      final v2 = buildSourceQuestion(id: 'v2');
      repo.store[v1.id] = v1;
      repo.store[v2.id] = v2;
      final source = buildSourceQuestion().copyWith(variantIds: ['v1', 'v2']);

      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: FakeLlmService(),
        modelId: 'model-x',
      );

      final result = await service.selectVariantForRetry(
        source,
        excludeVariantId: 'v1',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.id, 'v2');
    });

    test('falls back to original when linked variant is missing', () async {
      final repo = FakeQuestionRepository();
      final source = buildSourceQuestion().copyWith(variantIds: ['missing']);

      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: FakeLlmService(),
        modelId: 'model-x',
      );

      final result = await service.selectVariantForRetry(source);

      expect(result.isSuccess, isTrue);
      expect(result.data!.id, 'q1');
    });

    test(
      'returns failure when the variant read fails, not the original (#2771)',
      () async {
        final service = QuestionVariantService(
          questionRepo: FailingGetRepository(),
          llmService: FakeLlmService(),
          modelId: 'model-x',
        );
        final source = buildSourceQuestion().copyWith(variantIds: ['v1']);

        final result = await service.selectVariantForRetry(source);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Variant read failed'));
        expect(result.data, isNull);
      },
    );
  });

  group('QuestionVariantService variantGroupId + family', () {
    test('assigns a shared variantGroupId to source and variants', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final source = seededSource(repo);
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      final result = await generateForExistingSource(
        service,
        repo,
        source,
        count: 2,
      );

      expect(result.isSuccess, isTrue);
      final variants = result.data!;
      final groupId = repo.store[source.id]!.variantGroupId;
      expect(groupId, isNotEmpty);
      for (final v in variants) {
        expect(v.variantGroupId, groupId);
      }
      expect(repo.store[source.id]!.variantGroupId, groupId);
    });

    test(
      'reuses an existing variantGroupId instead of generating a new one',
      () async {
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(
          queuedResponses: [Result.success(validVariantJson)],
        );
        final source = seededSource(
          repo,
        ).copyWith(variantGroupId: 'vq-existing');
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        final result = await generateForExistingSource(
          service,
          repo,
          source,
          count: 2,
        );

        expect(result.isSuccess, isTrue);
        for (final v in result.data!) {
          expect(v.variantGroupId, 'vq-existing');
        }
      },
    );

    test('getVariantFamily returns base plus generated variants', () async {
      final repo = FakeQuestionRepository();
      final llm = FakeLlmService(
        queuedResponses: [Result.success(validVariantJson)],
      );
      final source = seededSource(repo);
      final service = QuestionVariantService(
        questionRepo: repo,
        llmService: llm,
        modelId: 'model-x',
      );

      await generateForExistingSource(service, repo, source, count: 2);
      final familyResult = await service.getVariantFamily(source);

      expect(familyResult.isSuccess, isTrue);
      // base + 2 variants
      expect(familyResult.data!.length, 3);
      expect(familyResult.data!.map((q) => q.id), contains(source.id));
    });
  });

  group('QuestionVariantService feature attribution', () {
    // Regression test for prep-question-variant-generation-tokens-misattributed:
    // QuestionVariantService.generateVariants() must use feature: 'question_variants'
    // (not 'question_variant_generation') so that LlmTaskType.fromFeature maps it
    // to LlmTaskType.background — a prep-category key — and actual LLM tokens
    // are attributed to prep, never live 'generation'.
    test(
      'generateVariants passes feature "question_variants" to LLM service',
      () async {
        final repo = FakeQuestionRepository();
        final llm = FakeLlmService(
          queuedResponses: [Result.success(validVariantJson)],
        );
        final service = QuestionVariantService(
          questionRepo: repo,
          llmService: llm,
          modelId: 'model-x',
        );

        await generateForExistingSource(
          service,
          repo,
          buildSourceQuestion(),
          count: 1,
        );

        expect(llm.requestedFeatures, isNotEmpty);
        expect(llm.requestedFeatures, everyElement('question_variants'));
      },
    );

    test('feature question_variants maps to background, never generation', () {
      expect(
        LlmTaskType.fromFeature('question_variants'),
        equals(LlmTaskType.background),
      );
    });

    test(
      '"question_variant_generation" also maps to background (defensive)',
      () {
        // The old feature string must not misclassify as generation even if
        // it leaks through any call site.
        expect(
          LlmTaskType.fromFeature('question_variant_generation'),
          equals(LlmTaskType.background),
        );
      },
    );

    test(
      'PrepBudgetService totalLiveTokens excludes question_variants actuals',
      () {
        // Simulate the full chain: fromFeature('question_variants') → background
        // → _recordCompletion records taskType 'background' on the meter.
        final meter = LlmUsageMeter();
        final taskType = LlmTaskType.fromFeature('question_variants')?.name;
        meter.recordUsage(
          id: 'qv_actual',
          feature: 'question_variants',
          modelId: 'gpt-4o',
          inputTokens: 5000,
          outputTokens: 3000,
          taskType: taskType,
        );
        // A concurrent live teaching call inflates the live bucket.
        meter.recordUsage(
          id: 'live_tutor',
          feature: 'tutor',
          modelId: 'gpt-4o',
          inputTokens: 4000,
          outputTokens: 2000,
          taskType: 'teaching',
        );

        final budget = PrepBudgetService(meter: meter);

        // Actual question-variant tokens are prep (under 'background'),
        // so live tokens do NOT include them.
        expect(budget.totalPrepTokens(), 8000);
        expect(budget.totalLiveTokens(), 6000);
        expect(
          budget.totalPrepTokens() + budget.totalLiveTokens(),
          meter.getTotalTokens(),
        );

        // No tokens leaked into the live 'generation' bucket.
        expect(meter.getTotalTokensPerTaskType()['generation'], isNull);
      },
    );
  });

  group('QuestionVariantService handled-error paths', () {
    /// Runs [run] while capturing every [debugPrint] line so tests can
    /// assert on the log level the service actually used.
    Future<List<String>> captureDebugPrint(Future<void> Function() run) async {
      final captured = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        captured.add(message ?? '');
      };
      try {
        await run();
      } finally {
        debugPrint = original;
      }
      return captured;
    }

    test(
      'generateVariants returns failure and logs at warn level when storage throws',
      () async {
        final service = QuestionVariantService(
          questionRepo: ThrowingQuestionRepository(),
          llmService: FakeLlmService(
            queuedResponses: [Result.success(validVariantJson)],
          ),
          modelId: 'model-x',
        );

        Result<List<Question>>? result;
        final logs = (await captureDebugPrint(() async {
          result = await service.generateVariants(buildSourceQuestion());
        })).join('\n');

        expect(result!.isFailure, isTrue);
        expect(
          result!.error,
          contains('QuestionVariantService.generateVariants'),
        );
        // Handled error paths must log at warning level, never error level.
        expect(logs, contains('[W][QuestionVariantService]'));
        expect(logs, isNot(contains('[E][QuestionVariantService]')));
      },
    );

    test(
      'selectVariantForRetry returns failure and logs at warn level when storage throws',
      () async {
        final service = QuestionVariantService(
          questionRepo: ThrowingQuestionRepository(),
          llmService: FakeLlmService(),
          modelId: 'model-x',
        );

        Result<Question>? result;
        final logs = (await captureDebugPrint(() async {
          result = await service.selectVariantForRetry(
            buildSourceQuestion().copyWith(variantIds: ['v1']),
          );
        })).join('\n');

        expect(result!.isFailure, isTrue);
        expect(
          result!.error,
          contains('QuestionVariantService.selectVariantForRetry'),
        );
        expect(logs, contains('[W][QuestionVariantService]'));
        expect(logs, isNot(contains('[E][QuestionVariantService]')));
      },
    );

    test(
      'getVariantFamily returns failure and logs at warn level when storage throws',
      () async {
        final service = QuestionVariantService(
          questionRepo: ThrowingQuestionRepository(),
          llmService: FakeLlmService(),
          modelId: 'model-x',
        );

        Result<List<Question>>? result;
        final logs = (await captureDebugPrint(() async {
          result = await service.getVariantFamily(
            buildSourceQuestion().copyWith(variantGroupId: 'vq-1'),
          );
        })).join('\n');

        expect(result!.isFailure, isTrue);
        expect(
          result!.error,
          contains('QuestionVariantService.getVariantFamily'),
        );
        expect(logs, contains('[W][QuestionVariantService]'));
        expect(logs, isNot(contains('[E][QuestionVariantService]')));
      },
    );
  });
}
