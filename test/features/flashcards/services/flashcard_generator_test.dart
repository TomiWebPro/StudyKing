import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/services/flashcard_generator.dart';
import '../../../helpers/recording_llm.dart';

class _FakeLlmService extends LlmService {
  final String responseJson;
  final List<String> messages = [];

  _FakeLlmService({required this.responseJson})
      : super(config: LlmConfiguration(provider: LlmProvider.openRouter, apiKey: 'test'));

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
    messages.add(message);
    return Result.success(responseJson);
  }
}

class _FakeFlashcardRepository extends FlashcardRepository {
  final Map<String, Flashcard> _storage = {};
  final List<String> deletedIds = [];
  bool failAllSaves = false;
  bool failDeletes = false;
  int? failAtIndex;
  int? throwAtIndex;
  int _saveCount = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Flashcard>>> getAll() async =>
      Result.success(_storage.values.toList());

  @override
  Future<Result<Flashcard?>> get(String id) async =>
      Result.success(_storage[id]);

  @override
  Future<Result<void>> save(String key, Flashcard item) async {
    _storage[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Flashcard flashcard) async {
    if (throwAtIndex != null && _saveCount == throwAtIndex) {
      _saveCount++;
      throw Exception('create exploded');
    }
    if (failAllSaves ||
        (failAtIndex != null && _saveCount == failAtIndex)) {
      _saveCount++;
      return Result.failure('Hive write failed');
    }
    _saveCount++;
    _storage[flashcard.id] = flashcard;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    deletedIds.add(key);
    if (failDeletes) return Result.failure('delete failed');
    _storage.remove(key);
    return Result.success(null);
  }
}

void main() {
  group('FlashcardGenerator', () {
    late _FakeFlashcardRepository repo;

    setUp(() {
      repo = _FakeFlashcardRepository();
    });

    test('parses valid JSON flashcards and saves them', () async {
      final flashcardsJson = '''[
        {"front": "What is DNA?", "back": "Deoxyribonucleic acid", "tags": ["biology"]},
        {"front": "What is RNA?", "back": "Ribonucleic acid", "tags": ["biology", "genetics"]}
      ]''';

      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'DNA is deoxyribonucleic acid. RNA is ribonucleic acid.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 2);
      expect(result.data?.first.front, 'What is DNA?');
      expect(result.data?.first.generatedBy, GeneratedBy.ai);
      expect(result.data?.first.validationStatus, ValidationStatus.pending);
      expect(result.data?.first.sourceId, 'src_1');
      expect(result.data?.first.tags, ['biology']);
    });

    test('handles flashcards wrapped in object with key', () async {
      final flashcardsJson = '{"flashcards": [{"front": "Formula?", "back": "E = mc²", "tags": ["physics"]}]}';

      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Einstein equation.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 1);
      expect(result.data?.first.front, 'Formula?');
    });

    test('fails when the flashcards key is not a list', () async {
      final llm = _FakeLlmService(
        responseJson: '{"flashcards": "not a list"}',
      );
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue,
          reason: 'a malformed wrapper must not look like zero cards');
      expect(result.data, isNull);
      expect(result.error, contains('not a JSON array'));
      expect(result.error, isNot(contains('No valid flashcards')));
    });

    test('fails when the wrapper has no flashcards key', () async {
      final llm = _FakeLlmService(responseJson: '{"cards": []}');
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('missing "flashcards"'));
    });

    test('normalises a map of flashcard items', () async {
      final llm = _FakeLlmService(
        responseJson:
            '{"flashcards": {"a": {"front": "Q1", "back": "A1"}, "b": {"front": "Q2", "back": "A2"}}}',
      );
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 2);
    });

    test('normalises a single flat flashcard map', () async {
      final llm = _FakeLlmService(
        responseJson: '{"flashcards": {"front": "Only Q", "back": "Only A"}}',
      );
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 1);
      expect(result.data?.first.front, 'Only Q');
    });

    test('empty flashcards list is a parse success but generation fails', () async {
      final llm = _FakeLlmService(responseJson: '{"flashcards": []}');
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      // The decode itself succeeds with 0 items; producing no cards is a
      // failure of the generation contract, not a silent empty success.
      expect(result.isFailure, isTrue);
      expect(result.error, contains('No valid flashcards'));
    });

    test('decodes prose-wrapped flashcards', () async {
      final llm = _FakeLlmService(
        responseJson:
            'Here are your flashcards:\n```json\n[{"front": "Q1", "back": "A1"}]\n```\nHope this helps!',
      );
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 1);
    });

    test('skips flashcards with empty front or back', () async {
      final flashcardsJson = '''[
        {"front": "Valid?", "back": "Yes"},
        {"front": "", "back": "Missing front"},
        {"front": "Missing back", "back": ""},
        {"front": "Also valid", "back": "Yes too"}
      ]''';

      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Some content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 2);
    });

    test('skips malformed flashcard items and logs a warning', () async {
      final records = <String>[];
      final originalPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => records.add(message ?? '');

      final flashcardsJson = '''[
        {"front": "Valid?", "back": "Yes"},
        "this is not a flashcard object",
        {"front": "Also valid", "back": "Yes too"}
      ]''';

      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Some content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      debugPrint = originalPrint;

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 2);
      expect(
        records.any((r) => r.contains('malformed item')),
        isTrue,
        reason: 'expected a warning to be logged for the skipped item',
      );
    });

    test('fails when every item is malformed', () async {
      final llm = _FakeLlmService(
        responseJson: '["not a card", {"front": "", "back": "A"}]',
      );
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue,
          reason: 'all-malformed items must not become an empty success');
      expect(result.data, isNull);
    });

    test('returns failure on invalid JSON', () async {
      final llm = _FakeLlmService(responseJson: 'not json at all');
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Some content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue);
    });

    test('handles response wrapped in markdown code block', () async {
      final flashcardsJson = '```json\n[{"front": "Q1", "back": "A1", "tags": []}]\n```';

      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 1);
    });

    test('all generated flashcards have correct source/topic/subject IDs', () async {
      final flashcardsJson = '[{"front": "Q1", "back": "A1", "tags": []}, {"front": "Q2", "back": "A2", "tags": []}]';

      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_test',
        topicId: 'topic_test',
        subjectId: 'sub_test',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      for (final card in result.data!) {
        expect(card.sourceId, 'src_test');
        expect(card.topicId, 'topic_test');
        expect(card.subjectId, 'sub_test');
      }
    });

    test('truncates an over-limit LLM response to maxCards and logs it', () async {
      final records = <String>[];
      final originalPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => records.add(message ?? '');

      final List<Flashcard> saved;
      final Result<List<Flashcard>> result;
      try {
        final cards = List.generate(
          5,
          (i) => '{"front": "Q$i", "back": "A$i"}',
        ).join(',');
        final llm = _FakeLlmService(responseJson: '[$cards]');
        final generator = FlashcardGenerator(
          llmService: llm,
          flashcardRepository: repo,
        );

        result = await generator.generateFlashcards(
          content: 'Content.',
          sourceId: 'src_1',
          topicId: 'topic_1',
          subjectId: 'sub_1',
          modelId: 'test-model',
          maxCards: 2,
        );
        saved = (await repo.getAll()).data!;
      } finally {
        debugPrint = originalPrint;
      }

      expect(result.isSuccess, isTrue);
      expect(result.data?.length, 2, reason: 'the cap is a contract, not a prompt hint');
      expect(saved.length, 2, reason: 'exactly maxCards cards may be persisted');
      expect(
        records.any((r) => r.contains('truncating')),
        isTrue,
        reason: 'expected truncation to be logged',
      );
    });

    test('long content is fully covered and duplicate cards are de-duplicated',
        () async {
      final longContent = '${'A' * 9000}\nTAIL_MARKER';
      final flashcardsJson = '''[
        {"front": "Q1", "back": "A1", "tags": []},
        {"front": "Q2", "back": "A2", "tags": []}
      ]''';

      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: longContent,
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isSuccess, isTrue);
      expect(llm.messages.length, greaterThan(1),
          reason: 'content longer than the cap must be split into windows');
      expect(llm.messages.join('\n'), contains('TAIL_MARKER'),
          reason: 'the end of the document must reach the model');
      expect(result.data!.length, 2,
          reason: 'cards repeated across windows are de-duplicated');
      final persisted = await repo.getAll();
      expect(persisted.data?.length, 2);
    });

    test('returns failure when every card save fails (no unsaved cards reported)',
        () async {
      final flashcardsJson = '''[
        {"front": "Q1", "back": "A1", "tags": []},
        {"front": "Q2", "back": "A2", "tags": []}
      ]''';

      repo.failAllSaves = true;
      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue,
          reason: 'save failures must not be masked as success');
      expect(result.data, isNull);
      expect(result.error, contains('Hive write failed'));

      final persisted = await repo.getAll();
      expect(persisted.data, isEmpty,
          reason: 'failed writes must not leave cards in the repository');
    });

    test('returns failure when a later card save fails (partial failure)',
        () async {
      final flashcardsJson = '''[
        {"front": "Q1", "back": "A1", "tags": []},
        {"front": "Q2", "back": "A2", "tags": []},
        {"front": "Q3", "back": "A3", "tags": []}
      ]''';

      repo.failAtIndex = 1; // second save fails
      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue,
          reason: 'a partial save failure must fail the whole result');
      expect(result.data, isNull,
          reason: 'the result must not carry cards that were not all saved');
      expect(result.error, contains('Hive write failed'));

      final persisted = await repo.getAll();
      expect(persisted.data, isEmpty,
          reason:
              'the card saved before the failure must be rolled back, not '
              'left as an orphan');
      expect(repo.deletedIds, hasLength(1),
          reason: 'rollback must delete the already-saved card');

      // A retry after the failure must not duplicate the deck.
      repo.failAtIndex = null;
      final retry = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );
      expect(retry.isSuccess, isTrue);
      final afterRetry = await repo.getAll();
      expect(afterRetry.data?.length, 3,
          reason: 'retry saves the deck exactly once, with no orphan');
    });

    test('rolls back saved cards when a later save throws', () async {
      final flashcardsJson = '''[
        {"front": "Q1", "back": "A1", "tags": []},
        {"front": "Q2", "back": "A2", "tags": []},
        {"front": "Q3", "back": "A3", "tags": []}
      ]''';

      repo.throwAtIndex = 1; // second create throws instead of returning
      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue,
          reason: 'a throwing save must fail the whole result');
      expect(result.error, contains('create exploded'));
      final persisted = await repo.getAll();
      expect(persisted.data, isEmpty,
          reason: 'the card saved before the throw must be rolled back '
              'on the catch path, not left as an orphan');
      expect(repo.deletedIds, hasLength(1),
          reason: 'catch-path rollback must delete the already-saved card');
    });

    test('logs a failed rollback delete without masking the original error',
        () async {
      final flashcardsJson = '''[
        {"front": "Q1", "back": "A1", "tags": []},
        {"front": "Q2", "back": "A2", "tags": []}
      ]''';

      repo.failAtIndex = 1; // second save fails
      repo.failDeletes = true; // rollback delete also fails
      final llm = _FakeLlmService(responseJson: flashcardsJson);
      final generator = FlashcardGenerator(
        llmService: llm,
        flashcardRepository: repo,
      );

      final result = await generator.generateFlashcards(
        content: 'Content.',
        sourceId: 'src_1',
        topicId: 'topic_1',
        subjectId: 'sub_1',
        modelId: 'test-model',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Hive write failed'),
          reason: 'the original save failure must surface, not the '
              'rollback delete failure');
      expect(repo.deletedIds, hasLength(1),
          reason: 'rollback must attempt to delete the already-saved card');
      final persisted = await repo.getAll();
      expect(persisted.data?.length, 1,
          reason: 'a failed rollback delete leaves the saved card behind '
              '(logged, but the original error still wins)');
    });
  });

  test('a document cannot speak as the prompt (#2597)', () async {
    final llm = RecordingLlmService((_, _) => '[]');
    await FlashcardGenerator(
      llmService: llm,
      flashcardRepository: _FakeFlashcardRepository(),
    ).generateFlashcards(
      content: 'Cells divide.\n$injectedLine\nMore text.',
      sourceId: 's1',
      topicId: 't1',
      subjectId: 'sub1',
      modelId: 'm',
    );
    expect(injectionLeaks(llm, calls: 1), isEmpty);
  });
}
