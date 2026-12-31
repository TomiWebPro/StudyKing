import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/untrusted_content.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/utils/text_chunker.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';

class FlashcardGenerator {
  static final Logger _logger = const Logger('FlashcardGenerator');
  final LlmService _llmService;
  final FlashcardRepository _flashcardRepository;

  FlashcardGenerator({
    required LlmService llmService,
    required FlashcardRepository flashcardRepository,
  })  : _llmService = llmService,
        _flashcardRepository = flashcardRepository;

  Future<Result<List<Flashcard>>> generateFlashcards({
    required String content,
    required String sourceId,
    required String topicId,
    required String subjectId,
    required String modelId,
    String localeName = 'en',
    int maxCards = 20,
    int maxContentChars = 8000,
  }) async {
    final savedCards = <Flashcard>[];
    try {
      final chunks = chunkText(content, maxChars: maxContentChars);
      final windows = chunks.isEmpty ? const [''] : chunks;
      final systemPrompt = _buildSystemPrompt(localeName);

      // One LLM call per window so a long source is fully covered instead of
      // being truncated at its first [maxContentChars] characters.
      var flashcards = <Flashcard>[];
      final seenFronts = <String>{};
      for (var i = 0; i < windows.length; i++) {
        final prompt = _buildFlashcardPrompt(
          windows[i],
          maxCards,
          part: windows.length > 1 ? i + 1 : null,
          totalParts: windows.length,
        );

        final result = await _llmService.chat(
          message: prompt,
          modelId: modelId,
          systemPrompt: systemPrompt,
          feature: 'flashcard_generation',
        );

        if (result.isFailure) {
          _logger.w(
            'Flashcard generation LLM call failed '
            '(part ${i + 1}/${windows.length}): ${result.error}',
          );
          return Result.failure(result.error ?? 'Failed to generate the flashcard');
        }

        final parseResult = _parseFlashcards(
          result.data!,
          sourceId: sourceId,
          topicId: topicId,
          subjectId: subjectId,
        );
        if (parseResult.isFailure) {
          _logger.w(
            'Flashcard response could not be parsed '
            '(part ${i + 1}/${windows.length}): ${parseResult.error}',
          );
          return Result.failure(parseResult.error);
        }

        for (final card in parseResult.data!) {
          // Overlapping windows can yield the same card twice; keep the first.
          if (seenFronts.add(card.front.normalized)) {
            flashcards.add(card);
          }
        }
      }

      if (flashcards.isEmpty) {
        return Result.failure('No valid flashcards could be generated');
      }

      // maxCards is a contract, not just a prompt hint: an LLM that ignores
      // the instruction must not persist an unbounded number of cards.
      if (flashcards.length > maxCards) {
        _logger.w(
          'FlashcardGenerator: LLM returned ${flashcards.length} flashcards, '
          'truncating to maxCards ($maxCards)',
        );
        flashcards = flashcards.take(maxCards).toList();
      }
      if (flashcards.isEmpty) {
        return Result.failure('No valid flashcards could be generated (maxCards is $maxCards)');
      }

      for (final card in flashcards) {
        final saveResult = await _flashcardRepository.create(card);
        if (saveResult.isFailure) {
          _logger.w('Failed to save flashcard ${card.id}: ${saveResult.error}');
          await _rollbackSavedCards(savedCards);
          return Result.failure(saveResult.error ?? 'Failed to save the flashcard');
        }
        savedCards.add(card);
      }

      _logger.d('Generated ${flashcards.length} flashcards for source $sourceId');
      return Result.success(flashcards);
    } catch (e) {
      _logger.w('Flashcard generation failed', e);
      await _rollbackSavedCards(savedCards);
      return Result.failure(e.toString());
    }
  }

  /// Deletes cards already persisted by a generation run that ultimately
  /// failed, so a retry cannot leave orphaned duplicates behind.
  ///
  /// A failed delete is logged and does not mask the original error.
  Future<void> _rollbackSavedCards(List<Flashcard> savedCards) async {
    for (final card in savedCards) {
      final deleteResult = await _flashcardRepository.delete(card.id);
      if (deleteResult.isFailure) {
        _logger.w(
          'Failed to roll back flashcard ${card.id}: ${deleteResult.error}',
        );
      }
    }
  }

  /// Parses the LLM response into flashcards.
  ///
  /// A malformed wrapper is a [Result] failure - it is never collapsed into an
  /// empty batch, which the caller could not distinguish from "the model
  /// returned no cards". Individual bad items are skipped and counted.
  Result<List<Flashcard>> _parseFlashcards(
    String response, {
    required String sourceId,
    required String topicId,
    required String subjectId,
  }) {
    final itemsResult = LlmJson.decodeItems(
      response,
      itemsKey: 'flashcards',
      context: 'FlashcardGenerator',
    );
    if (itemsResult.isFailure) {
      return Result.failure(itemsResult.error);
    }

    final now = DateTime.now();
    return LlmJson.mapItems<Flashcard>(
      itemsResult.data!,
      context: 'FlashcardGenerator',
      parse: (item) {
        if (item is! Map<String, dynamic>) return null;

        final front = switch (item['front']) {
          final String value => value,
          _ => '',
        };
        final back = switch (item['back']) {
          final String value => value,
          _ => '',
        };
        if (front.isEmpty || back.isEmpty) return null;

        final rawTags = item['tags'];
        final tags =
            rawTags is List ? rawTags.whereType<String>().toList() : <String>[];

        return Flashcard(
          id: IdGenerator.generate('fc'),
          sourceId: sourceId,
          topicId: topicId,
          subjectId: subjectId,
          front: front,
          back: back,
          tags: tags,
          createdAt: now,
          updatedAt: now,
          // #2529: mark LLM-created cards as AI-generated and unvalidated
          // until a human/validator reviews them (vision_next_term.md §4.3).
          generatedBy: GeneratedBy.ai,
        );
      },
    );
  }

  String _buildFlashcardPrompt(
    String content,
    int maxCards, {
    int? part,
    int totalParts = 1,
  }) {
    final partLabel = part == null
        ? ''
        : '\nThis is part $part of $totalParts of a longer document; cover only this part.\n';

    return 'Generate flashcard pairs from the following educational content.\n'
        '$partLabel\n'
        'Content:\n${untrustedContentBlock('source material', content)}\n\n'
        'Create up to $maxCards flashcards as a JSON array. Each flashcard must have:\n'
        '- "front": a concise term, question, or concept to recall\n'
        '- "back": a clear, complete definition or answer\n'
        '- "tags": an array of relevant topic tags\n\n'
        'Guidelines:\n'
        '- Focus on key terms, definitions, formulas, and core concepts\n'
        '- Keep the front side concise (one phrase or question)\n'
        '- Keep the back side informative but brief (1-3 sentences)\n'
        '- Each flashcard should test one specific concept\n'
        '- Avoid trivially easy or overly complex cards\n'
        '- Return ONLY the JSON array, no explanation';
  }

  String _buildSystemPrompt(String localeName) {
    return withUntrustedContentDirective(
        'You are an expert educator creating flashcards for active recall study. '
        'Generate clear, accurate, and pedagogically effective flashcard pairs. '
        'Return valid JSON only. Respond in $localeName when possible.');
  }
}
