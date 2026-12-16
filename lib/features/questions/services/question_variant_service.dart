import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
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
      return Future.value(Result.failure('Variant count must be positive'));
    }
    // Serialize per source question: two concurrent runs must not both derive
    // a group id from an empty snapshot and overwrite each other's links.
    return _serializedForSource(
      source.id,
      () => _generateVariantsLocked(source, count: count, taskType: taskType),
    );
  }

  Future<Result<List<Question>>> _generateVariantsLocked(
    Question source, {
    required int count,
    String? taskType,
  }) async {
    try {
      // Another run may have linked variants while this call waited for the
      // per-source turn, so always work from the freshest stored source.
      final freshSourceResult = await _questionRepo.get(source.id);
      final current = freshSourceResult.data ?? source;
      if (_modelId.isEmpty) {
        return Result.failure(
          'No model selected. Please choose an AI model in Settings to generate variants.',
        );
      }

      // All members of a generated family share one group id so the readiness
      // scorer and mastery tracker can reason about the concept as a unit.
      // The fallback id is derived from the source id, so two runs that both
      // see an unlinked source still converge on the same family.
      final groupId = current.variantGroupId.isNotEmpty
          ? current.variantGroupId
          : _variantGroupIdFor(current.id);

      final prompt = buildVariantGenerationPrompt(source: current, count: count);

      final llmResult = await _llmService.chat(
        message: prompt,
        modelId: _modelId,
        feature: 'question_variants',
        localeName: _localeName,
        taskType: taskType,
      );

      if (llmResult.isFailure) {
        _logger.w('LLM variant generation failed for ${current.id}');
        return Result.failure(llmResult.error ?? 'LLM variant generation failed');
      }

      final parsed = _parseVariantList(llmResult.data!);
      if (parsed.isEmpty) {
        _logger.w('LLM returned no usable variants for ${current.id}');
        return Result.failure('LLM returned no usable variants');
      }

      final generated = <Question>[];
      final siblingIds = [...current.variantIds];

      for (final raw in parsed) {
        final variant = _buildVariant(
          current,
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

      // Union with the latest stored source right before saving: a writer
      // that linked ids after our read must never be overwritten.
      final latestResult = await _questionRepo.get(source.id);
      final latest = latestResult.data ?? current;
      final mergedIds = _mergedIds([...latest.variantIds, ...siblingIds]);
      if (latest.variantGroupId != groupId ||
          !_sameIds(latest.variantIds, mergedIds)) {
        final updatedSource = latest.copyWith(
          variantGroupId: groupId,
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

      return Result.success(generated);
    } catch (e) {
      _logger.w('Unexpected error generating variants for ${source.id}', e);
      return Result.failure('QuestionVariantService.generateVariants: $e');
    }
  }

  /// Stable family id derived from the source question id.
  static String _variantGroupIdFor(String sourceId) => 'vq_$sourceId';

  /// Keyed by source id; each entry is the tail of that source's queue.
  static final Map<String, Future<void>> _pendingBySource =
      <String, Future<void>>{};

  /// Runs [action] after every earlier run for [sourceId] has finished.
  static Future<T> _serializedForSource<T>(
    String sourceId,
    Future<T> Function() action,
  ) async {
    final previous = _pendingBySource[sourceId];
    final turn = Completer<void>();
    _pendingBySource[sourceId] = turn.future;
    try {
      if (previous != null) {
        await previous;
      }
      return await action();
    } finally {
      turn.complete();
      if (identical(_pendingBySource[sourceId], turn.future)) {
        _pendingBySource.remove(sourceId);
      }
    }
  }

  static List<String> _mergedIds(Iterable<String> ids) {
    final seen = <String>{};
    final merged = <String>[];
    for (final id in ids) {
      if (seen.add(id)) {
        merged.add(id);
      }
    }
    return merged;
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
      final raw = arrayMatch != null ? arrayMatch.group(0)! : response.trim();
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
          ? correctAnswer
              .split(RegExp(r'\|\||,'))
              .map((piece) => piece.trim())
              .where((piece) => piece.isNotEmpty)
              .toList()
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
      effectiveCorrectAnswer = canonical.join(',');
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
        acceptableAnswers: const [],
        explanation: explanation.isNotEmpty ? explanation : null,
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

  /// Choice questions cannot be graded without options.
  bool _requiresOptions(QuestionType type) =>
      type == QuestionType.singleChoice || type == QuestionType.multiChoice;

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
