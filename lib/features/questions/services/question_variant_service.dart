import 'dart:math';

import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/services/question_variant_decoder.dart';
import 'package:studyking/features/questions/services/question_variant_prompts.dart';

/// Generates and links concept-preserving, value-varying variants of a question.
///
/// Variants are used by adaptive practice / spaced repetition to re-test the
/// same concept with different values, which prevents rote memorisation and
/// strengthens retention. Generation is delegated to an LLM; persisted variants
/// are cross-linked to the source question (and to each other) via
/// [Question.variantIds].
///
/// All public methods return [Result] and never throw.
class QuestionVariantService {
  static final Logger _logger = const Logger('QuestionVariantService');

  final QuestionRepository _questionRepo;
  final LlmService _llmService;
  final String _modelId;
  final String _localeName;
  final Random _random;
  final QuestionVariantDecoder _decoder = const QuestionVariantDecoder();

  /// Authoritative in-flight guard for variant generation, keyed by source
  /// question id. A screen-held guard is defense-in-depth only: the mentor
  /// prep-queue tool (and any future caller) reaches this service directly, so
  /// overlapping generations for one source are deduplicated here (#2770,
  /// #2892).
  final InFlightGuard _generationGuard = InFlightGuard();

  QuestionVariantService({
    required QuestionRepository questionRepo,
    required LlmService llmService,
    required String modelId,
    String localeName = 'en',
    Random? random,
  }) : _questionRepo = questionRepo,
       _llmService = llmService,
       _modelId = modelId,
       _localeName = localeName,
       _random = random ?? Random();

  /// Generates [count] concept-preserving variants of [source] via the LLM.
  ///
  /// Each generated variant is persisted and cross-linked to the source (and to
  /// its sibling variants) through [Question.variantIds]. The source question's
  /// own [Question.variantIds] is updated to include every new variant id.
  ///
  /// Returns the list of newly generated variant [Question]s on success. If the
  /// source already had variants, the new ones are appended (deduplicated).
  Future<Result<List<Question>>> generateVariants(
    Question source, {
    int count = 3,
    String? taskType,
  }) {
    if (count <= 0) {
      return Future.value(
        Result<List<Question>>.failure('Variant count must be positive'),
      );
    }
    // Concurrent callers for one source share the same future instead of
    // starting a second LLM generation and splitting the variant family.
    return _generationGuard.run(
      source.id,
      () => _generateVariantsOnce(source, count: count, taskType: taskType),
    );
  }

  /// The actual generation work, serialised per source by [generateVariants].
  Future<Result<List<Question>>> _generateVariantsOnce(
    Question source, {
    required int count,
    String? taskType,
  }) async {
    try {
      if (_modelId.isEmpty) {
        return Result.failure(
          'No model selected. Please choose an AI model in Settings to generate variants.',
        );
      }

      // All members of a generated family share one group id so the readiness
      // scorer and mastery tracker can reason about the concept as a unit.
      final groupId = source.variantGroupId.isNotEmpty
          ? source.variantGroupId
          : IdGenerator.generate('vq');

      final prompt = buildVariantGenerationPrompt(source: source, count: count);

      final llmResult = await _llmService.chat(
        message: prompt,
        modelId: _modelId,
        feature: 'question_variants',
        localeName: _localeName,
        taskType: taskType,
      );

      if (llmResult.isFailure) {
        _logger.w(
          'LLM variant generation failed for ${source.id}',
          llmResult.error,
        );
        return Result.failure(llmResult.error ?? 'LLM variant generation failed');
      }
      // Defensive: Result.success always carries a non-null payload today.
      final llmData = llmResult.data;
      if (llmData == null) {
        _logger.w(
          'LLM variant generation returned null payload for ${source.id}',
        );
        return Result.failure('LLM variant generation failed');
      }

      final containerResult = _decoder.decodeContainer(llmData);
      if (containerResult.isFailure) {
        _logger.w(
          'LLM returned no usable variants for ${source.id}: ${containerResult.error}',
        );
        return Result.failure(
          containerResult.error ?? 'LLM returned no usable variants',
        );
      }
      final parsed = containerResult.data!;

      final generated = <Question>[];
      final siblingIds = [...source.variantIds];

      for (final raw in parsed) {
        final draftResult = _decoder.decodeVariant(raw, type: source.type);
        if (draftResult.isFailure) {
          _logger.w('Skipping variant for ${source.id}: ${draftResult.error}');
          continue;
        }
        final variant = _buildVariant(
          source,
          draftResult.data!,
          groupId: groupId,
          siblingIds: siblingIds,
        );
        final saveResult = await _questionRepo.create(variant);
        if (saveResult.isFailure) {
          _logger.w(
            'Failed to persist variant ${variant.id}',
            saveResult.error,
          );
          continue;
        }
        generated.add(variant);
        siblingIds.add(variant.id);
      }

      if (generated.isEmpty) {
        return Result.failure('Failed to persist any generated variants');
      }

      // Cross-link each variant to its *later* siblings: variants are
      // persisted one-by-one above, so an early-generated variant's stored
      // variantIds can only name siblings that already existed at that
      // point. Now that the full sibling list is known, rewrite any variant
      // whose link list is incomplete so every member lists the source and
      // all of its siblings (letting e.g. selectVariantForRetry pick a
      // later sibling from an earlier variant).
      for (var i = 0; i < generated.length; i++) {
        final variant = generated[i];
        final desiredIds = <String>{
          source.id,
          for (final id in siblingIds)
            if (id != variant.id) id,
        }.toList();
        if (_sameIds(variant.variantIds, desiredIds)) continue;
        final relinked = variant.copyWith(variantIds: desiredIds);
        final relinkSave = await _questionRepo.save(variant.id, relinked);
        if (relinkSave.isFailure) {
          _logger.w(
            'Failed to cross-link variant ${variant.id} to final siblings',
            relinkSave.error,
          );
          return Result.failure(
            relinkSave.error ?? 'Failed to cross-link generated variants',
          );
        }
        generated[i] = relinked;
      }

      // Link the new variants through the repository's atomic union instead
      // of saving a stale snapshot: concurrent generations each add their own
      // ids inside one serialized critical section per source (#2892). The
      // repository re-reads the source, unions the ids and keeps an existing
      // group id, so the effective family id is read back from its result.
      final linkResult = await _questionRepo.addVariantLinks(
        source.id,
        variantIds: generated.map((v) => v.id).toList(),
        groupId: groupId,
      );
      if (linkResult.isFailure) {
        final error = linkResult.error ?? '';
        if (error.contains('Question_not_found')) {
          // The repository reports a missing key as a not-found failure; the
          // source was deleted while the LLM ran. Never resurrect it (#3441).
          _logger.w(
            'Source ${source.id} was deleted during variant generation; '
            'skipping source link-back',
          );
          return Result.failure(
            'Source question was deleted during variant generation',
          );
        }
        _logger.w(
          'Failed to update source variantIds for ${source.id}',
          linkResult.error,
        );
        // The variants are persisted but nothing links to them: delete them
        // so a failed source link cannot leave unreachable orphan rows that
        // every retry would accumulate.
        await _rollbackVariants(generated, source.id);
        return Result.failure(
          linkResult.error ?? 'Failed to link variants to source question',
        );
      }
      final mergedGroupId = linkResult.data?.variantGroupId ?? groupId;

      // A concurrent writer may have already given the family a group id
      // (#2892). The variants above were built with the pre-LLM [groupId], so
      // adopt the merged id on every generated variant too: a split family
      // silently loses mastery aggregation, family dedupe and retry
      // selection (#3417).
      for (var i = 0; i < generated.length; i++) {
        final variant = generated[i];
        if (variant.variantGroupId == mergedGroupId) continue;
        final regrouped = variant.copyWith(variantGroupId: mergedGroupId);
        final regroupSave = await _questionRepo.save(variant.id, regrouped);
        if (regroupSave.isFailure) {
          _logger.w(
            'Failed to regroup variant ${variant.id} into $mergedGroupId',
            regroupSave.error,
          );
          return Result.failure(
            regroupSave.error ?? 'Failed to regroup generated variants',
          );
        }
        generated[i] = regrouped;
      }

      return Result.success(generated);
    } catch (e) {
      _logger.w('Unexpected error generating variants for ${source.id}', e);
      return Result.failure('QuestionVariantService.generateVariants: $e');
    }
  }

  /// Deletes variants persisted before the source link save failed so they
  /// cannot become unreachable orphan rows. Best effort: a failed delete is
  /// logged with the variant id so the orphan can still be recovered.
  Future<void> _rollbackVariants(List<Question> variants, String sourceId) async {
    for (final variant in variants) {
      final deleteResult = await _questionRepo.delete(variant.id);
      if (deleteResult.isFailure) {
        _logger.w(
          'Failed to roll back orphan variant ${variant.id} for $sourceId',
          deleteResult.error,
        );
      }
    }
  }

  /// Picks a variant to use as an immediate retry after an incorrect answer.
  ///
  /// Selection is restricted to already-generated variants linked from
  /// [Question.variantIds] (it does not trigger LLM generation). [excludeVariantId]
  /// lets callers avoid re-showing a variant that was just attempted. If no
  /// usable variant exists, the original [question] is returned so callers can
  /// fall back to re-asking the same question.
  Future<Result<Question>> selectVariantForRetry(
    Question question, {
    String? excludeVariantId,
  }) async {
    try {
      final variantIds = question.variantIds
          .where((id) => id != excludeVariantId && id != question.id)
          .toList();

      if (variantIds.isEmpty) {
        return Result.success(question);
      }

      final pickId = variantIds[_random.nextInt(variantIds.length)];
      final getResult = await _questionRepo.get(pickId);
      if (getResult.isFailure) {
        _logger.w(
          'Failed to read linked variant $pickId for ${question.id}',
          getResult.error,
        );
        return Result.failure(getResult.error ?? 'Variant read failed');
      }
      final variant = getResult.data;
      if (variant == null) {
        _logger.w('Linked variant $pickId not found for ${question.id}');
        return Result.success(question);
      }

      return Result.success(variant);
    } catch (e) {
      _logger.w(
        'Unexpected error selecting retry variant for ${question.id}',
        e,
      );
      return Result.failure('QuestionVariantService.selectVariantForRetry: $e');
    }
  }

  /// Returns the full variant family (base + generated variants) for [question].
  ///
  /// Useful for the question-bank UI to display variant relationships and for
  /// the mastery/analytics layer to aggregate concept-level statistics.
  Future<Result<List<Question>>> getVariantFamily(Question question) async {
    try {
      if (question.variantGroupId.isNotEmpty) {
        return await _questionRepo.getByVariantGroupId(question.variantGroupId);
      }
      return await _questionRepo.getVariantFamily(question.id);
    } catch (e) {
      _logger.w(
        'Unexpected error loading variant family for ${question.id}',
        e,
      );
      return Result.failure('QuestionVariantService.getVariantFamily: $e');
    }
  }

  /// Builds a persistable variant from an already validated draft.
  ///
  /// The draft comes from [QuestionVariantDecoder], which rejects ungradable
  /// payloads (empty answer, missing options, answer not matching an option)
  /// before this builder runs - so invalid variants are skipped with a warning
  /// in the caller and never persisted: practice and exam grading refuse
  /// empty markschemes, so persisting one would create a question that can
  /// never be answered correctly.
  Question _buildVariant(
    Question source,
    QuestionVariantDraft draft, {
    required String groupId,
    required List<String> siblingIds,
  }) {
    final now = DateTime.now();
    final id = IdGenerator.generate('qv');
    final explanation = draft.explanation;

    final variantIds = <String>[source.id, ...siblingIds]
      ..removeWhere((v) => v == id);

    return Question(
      id: id,
      text: draft.text,
      type: source.type,
      difficulty: source.difficulty,
      subjectId: source.subjectId,
      topicId: source.topicId,
      variantIds: variantIds,
      variantGroupId: groupId,
      sourceIds: source.sourceIds,
      options: draft.options,
      allowedAnswerTypes: source.allowedAnswerTypes,
      markscheme: Markscheme(
        questionId: id,
        correctAnswer: draft.correctAnswer,
        acceptableAnswers: draft.acceptableAnswers,
        explanation: explanation.isNotEmpty ? explanation : null,
        steps: draft.steps,
      ),
      topic: source.topic,
      tags: source.tags,
      explanation: explanation.isNotEmpty ? explanation : source.explanation,
      // Truthful provenance: the LLM that generated this variant.
      model: _modelId.isEmpty ? null : _modelId,
      createdAt: now,
      updatedAt: now,
      // AI-generated variant: mark as unvalidated until reviewed
      // (vision_next_term.md §4.3).
      validationStatus: ValidationStatus.pending,
    );
  }

  /// Content comparison for variant id lists. `List ==` checks identity, so
  /// it always reports a change and forces a redundant source save.
  bool _sameIds(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
