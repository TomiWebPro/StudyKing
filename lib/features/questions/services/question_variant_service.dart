import 'dart:convert';
import 'dart:math';

import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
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
  })  : _questionRepo = questionRepo,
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

      final parsed = _parseVariantList(llmData);
      if (parsed.isEmpty) {
        _logger.w('LLM returned no usable variants for ${source.id}');
        return Result.failure('LLM returned no usable variants');
      }

      final generated = <Question>[];
      final siblingIds = [...source.variantIds];

      for (final raw in parsed) {
        final variant = _buildVariant(
          source,
          raw,
          groupId: groupId,
          siblingIds: siblingIds,
        );
        if (variant == null) {
          continue;
        }
        final saveResult = await _questionRepo.create(variant);
        if (saveResult.isFailure) {
          _logger.w('Failed to persist variant ${variant.id}', saveResult.error);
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

      // Ensure the base question is tagged with the family group id and links
      // back to every generated variant. Re-read it first and merge instead of
      // overwriting from the pre-LLM snapshot (#2892): another writer may have
      // linked variants or changed other fields while generation was running.
      final latestResult = await _questionRepo.get(source.id);
      final latest = latestResult.data;
      if (latestResult.isFailure) {
        _logger.w(
          'Failed to re-read source ${source.id} before linking variants',
          latestResult.error,
        );
      } else if (latest == null) {
        // The repository reports a missing key as success(null)
        // (core/data/repository.dart), so a source deleted while the LLM ran
        // is indistinguishable from "no data" here. Never fall back to the
        // pre-LLM snapshot in that case: saving it would resurrect the
        // deleted question (#3441, same class in ingestion: #3371).
        _logger.w(
          'Source ${source.id} was deleted during variant generation; '
          'skipping source link-back',
        );
        return Result.failure(
          'Source question was deleted during variant generation',
        );
      }
      final base = latest ?? source;
      final mergedGroupId =
          base.variantGroupId.isNotEmpty ? base.variantGroupId : groupId;
      final mergedIds = _mergedVariantIds(
        existing: base.variantIds,
        incoming: siblingIds,
        sourceId: source.id,
      );
      if (base.variantGroupId != mergedGroupId ||
          !_sameIds(base.variantIds, mergedIds)) {
        final updatedSource = base.copyWith(
          variantGroupId: mergedGroupId,
          variantIds: mergedIds,
        );
        final sourceSave = await _questionRepo.save(source.id, updatedSource);
        if (sourceSave.isFailure) {
          _logger.w('Failed to update source variantIds for ${source.id}',
              sourceSave.error);
          return Result.failure(
            sourceSave.error ?? 'Failed to link variants to source question',
          );
        }
      }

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
      _logger.w('Unexpected error selecting retry variant for ${question.id}', e);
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
      _logger.w('Unexpected error loading variant family for ${question.id}', e);
      return Result.failure('QuestionVariantService.getVariantFamily: $e');
    }
  }

  List<Map<String, dynamic>> _parseVariantList(String response) {
    try {
      final arrayMatch = RegExp(r'\[.*\]', dotAll: true).firstMatch(response);
      final raw = arrayMatch?.group(0) ?? response.trim();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (e) {
      _logger.w('Failed to parse variant JSON from LLM response', e);
      return const [];
    }
  }

  /// Builds a variant from untrusted LLM JSON, or returns `null` when the
  /// payload is ungradable or malformed.
  ///
  /// Invalid variants are skipped with a warning log and never persisted:
  /// practice and exam grading refuse empty markschemes, so persisting one
  /// would create a question that can never be answered correctly.
  /// All field reads use safe conversions so a mistyped value skips one
  /// variant instead of throwing mid-loop after earlier variants were saved.
  Question? _buildVariant(
    Question source,
    Map<String, dynamic> raw, {
    required String groupId,
    required List<String> siblingIds,
  }) {
    final correctAnswer = _stringField(raw, 'correctAnswer').trim();
    if (correctAnswer.isEmpty) {
      _logger.w('Skipping variant with empty correctAnswer for ${source.id}');
      return null;
    }

    final rawOptions = raw['options'];
    final List<String> options;
    if (rawOptions == null) {
      options = const [];
    } else if (rawOptions is List) {
      options = <String>[
        for (final e in rawOptions)
          if (e is String)
            e
          else if (e is num)
            e.toString(),
      ];
    } else {
      _logger.w('Skipping variant with malformed options for ${source.id}');
      return null;
    }

    if (_requiresOptions(source.type) && options.isEmpty) {
      _logger.w(
          'Skipping ${source.type.name} variant without options for ${source.id}');
      return null;
    }

    // Choice variants are unanswerable when no option matches the
    // (untrusted, LLM-supplied) correctAnswer. Require exactly one
    // normalized match per correct answer and remap to the canonical
    // option text, so a case/whitespace-different answer still persists
    // (pointing at the real option) while a paraphrase that matches no
    // option is skipped. Multi-choice answers may carry several choices
    // separated by ',' (the grading format) or '||' (the practice-card
    // format); each piece must match exactly one option.
    var effectiveCorrectAnswer = correctAnswer;
    if (_requiresOptions(source.type)) {
      final pieces = source.type == QuestionType.multiChoice
          ? MultiAnswerCodec.decode(correctAnswer)
          : [correctAnswer];
      final canonical = <String>[];
      var matchesExactlyOneEach = pieces.isNotEmpty;
      for (final piece in pieces) {
        final matches =
            options.where((option) => option.normalized == piece.normalized).toList();
        if (matches.length != 1) {
          matchesExactlyOneEach = false;
          break;
        }
        canonical.add(matches.single);
      }
      if (!matchesExactlyOneEach) {
        _logger.w(
            'Skipping ${source.type.name} variant whose correctAnswer matches no option exactly once for ${source.id}');
        return null;
      }
      effectiveCorrectAnswer = MultiAnswerCodec.encode(canonical);
    }

    final acceptableAnswers = _stringListField(raw, 'acceptableAnswers');
    final steps = _stepListField(raw, 'steps');
    // A stepByStep question without steps is ungradable: validateStepByStep
    // evaluates `steps.every(...)`, which is vacuously true for an empty list,
    // so such a variant would accept ANY answer as correct and poison mastery
    // with bogus correct attempts (#2093).
    if (source.type == QuestionType.stepByStep && steps.isEmpty) {
      _logger.w(
        'Skipping stepByStep variant without steps for ${source.id}',
      );
      return null;
    }

    final now = DateTime.now();
    final id = IdGenerator.generate('qv');
    final text = _stringField(raw, 'text', fallback: source.text);
    final explanation = _stringField(raw, 'explanation');

    final variantIds = <String>[source.id, ...siblingIds]
      ..removeWhere((v) => v == id);

    return Question(
      id: id,
      text: text,
      type: source.type,
      difficulty: source.difficulty,
      subjectId: source.subjectId,
      topicId: source.topicId,
      variantIds: variantIds,
      variantGroupId: groupId,
      sourceIds: source.sourceIds,
      options: options,
      allowedAnswerTypes: source.allowedAnswerTypes,
      markscheme: Markscheme(
        questionId: id,
        correctAnswer: effectiveCorrectAnswer,
        acceptableAnswers: acceptableAnswers,
        explanation: explanation.isNotEmpty ? explanation : null,
        steps: steps,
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

  /// Reads a string field from untrusted LLM JSON without throwing on
  /// mistyped values. Non-string scalars are stringified; maps, lists and
  /// null fall back to [fallback].
  String _stringField(Map<String, dynamic> raw, String key,
      {String fallback = ''}) {
    final value = raw[key];
    if (value is String) return value;
    if (value == null || value is Map || value is List) return fallback;
    return value.toString();
  }

  /// Reads a list of non-empty strings from untrusted LLM JSON, discarding
  /// non-string entries instead of throwing.
  List<String> _stringListField(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    if (value is! List) return const [];
    return value
        .whereType<String>()
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toList();
  }

  /// Reads a list of markscheme steps from untrusted LLM JSON, skipping
  /// malformed entries instead of throwing mid-parse.
  List<MarkSchemeStep> _stepListField(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    if (value is! List) return const [];
    final steps = <MarkSchemeStep>[];
    for (final entry in value) {
      if (entry is! Map) continue;
      try {
        final step = MarkSchemeStep.fromJson(
          Map<String, dynamic>.from(entry),
        );
        if (step.requiredAnswer.trim().isNotEmpty) {
          steps.add(step);
        }
      } catch (e) {
        _logger.w('Skipping malformed markscheme step: $entry', e);
      }
    }
    return steps;
  }

  /// Choice questions cannot be graded without options.
  bool _requiresOptions(QuestionType type) =>
      type == QuestionType.singleChoice || type == QuestionType.multiChoice;

  /// Order-preserving union of [existing] and [incoming] link ids, without
  /// duplicates and without the source question's own id.
  List<String> _mergedVariantIds({
    required List<String> existing,
    required List<String> incoming,
    required String sourceId,
  }) {
    final merged = <String>[];
    final seen = <String>{sourceId};
    for (final id in [...existing, ...incoming]) {
      if (seen.add(id)) merged.add(id);
    }
    return merged;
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
