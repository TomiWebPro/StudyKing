import 'dart:async';
import 'package:flutter/material.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class LessonAgentService {
  static final Logger _logger = const Logger('LessonAgentService');

  /// Per-call ceiling for source text interpolated into a lesson prompt (#939),
  /// mirroring the slide-deck (8000) and flashcard (8000) generators so a
  /// 250k-char textbook cannot overflow a small-context model in one call.
  static const int maxSourceCharsPerLessonPrompt = 8000;

  final LlmService _llmService;
  final String _modelId;
  final LessonRepository _lessonRepository;
  final LlmTaskManager? _taskManager;

  LessonAgentService({
    required LlmService llmService,
    required String modelId,
    required LessonRepository lessonRepository,
    required DatabaseService database,
    LlmTaskManager? taskManager,
  })  : _llmService = llmService,
        _modelId = modelId,
        _lessonRepository = lessonRepository,
        _taskManager = taskManager;

  /// Generates and persists a lesson.
  ///
  /// Returns `Result.failure` — never a placeholder lesson — when the LLM
  /// call fails, returns unparsable/empty blocks, or the repository create
  /// fails (#2743), so callers can distinguish a real lesson from a
  /// failure and must not announce a failed generation as ready.
  Future<Result<Lesson>> generateLesson({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String localeName,
    String feature = 'lesson_agent',
    String? taskType,
    String sourceId = '',
  }) async {
    final effectiveTaskType = taskType ?? LlmTaskType.fromFeature(feature)?.name;
    final taskId = _taskManager?.createTask(
          feature: feature,
          modelId: _modelId,
          taskType: effectiveTaskType,
        ) ??
        '';
    _taskManager?.startTask(taskId);

    // Run-scoped attribution id: stamped (via the ambient [prepAttributionKey]
    // zone value, exactly like IdleExecutor #575) as the default
    // [LlmTask.attributionId] on every per-call LlmTask created during this
    // run (#2171 keeps it out of sessionId), so the aggregation below can
    // never sweep in a concurrent tutor/prep task (#2242).
    final attributionId = taskId.isNotEmpty ? taskId : 'lesson_${const Uuid().v4()}';

    try {
      final blocksResult = await runZoned(
        () => _generateLessonBlocks(
          subjectId,
          topicId,
          topicTitle,
          localeName,
          feature,
          taskType,
        ),
        zoneValues: {prepAttributionKey: attributionId},
      );
      if (blocksResult.isFailure) {
        _taskManager?.failTask(
          taskId,
          blocksResult.error ?? 'Lesson generation failed',
        );
        return Result.failure(blocksResult.error);
      }

      final saveResult = await _stampAndSaveLesson(
        subjectId: subjectId,
        topicId: topicId,
        topicTitle: topicTitle,
        blocks: blocksResult.data!,
        difficulty: 3,
        sourceId: sourceId,
      );
      if (saveResult.isFailure) {
        _taskManager?.failTask(
          taskId,
          saveResult.error ?? 'Failed to save lesson',
        );
        return Result.failure(saveResult.error);
      }
      final lesson = saveResult.data!;

      // Aggregate tokens from LLM-service tasks attributed to THIS run only
      // (matched by the attribution id above), then finish the parent with
      // [LlmTaskManager.completeAggregatedTask] so portal totals count the
      // per-call children once instead of parent + children (#889, #2242).
      var totalTokens = 0;
      var totalCost = 0.0;
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (t.id == taskId ||
              (t.attributionId ?? t.sessionId) != attributionId) {
            continue;
          }
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
        }
      }
      _taskManager?.completeAggregatedTask(
        taskId,
        tokensUsed: totalTokens,
        estimatedCost: totalCost,
      );
      return Result.success(lesson);
    } catch (e) {
      _logger.w('Failed to generate lesson', e);
      _taskManager?.failTask(taskId, e.toString());
      return Result.failure(e.toString());
    }
  }

  /// Shared save path for both lesson entry points (#2743): stamps every
  /// block with the new lesson's id, builds the AI-generated (pending
  /// validation) lesson and persists it, propagating repository errors
  /// instead of collapsing them to `null`.
  Future<Result<Lesson>> _stampAndSaveLesson({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required List<LessonBlock> blocks,
    int difficulty = 1,
    String sourceId = '',
  }) async {
    final lessonId = const Uuid().v4();
    // Both ids are stamped here, after the lesson id exists (#1988): the
    // parser leaves lessonId empty and callers index blocks by lessonId.
    final stampedBlocks = blocks
        .map((b) => b.copyWith(lessonId: lessonId, subjectId: subjectId))
        .toList();
    final lesson = Lesson(
      id: lessonId,
      subjectId: subjectId,
      title: topicTitle,
      topicId: topicId,
      blocks: stampedBlocks,
      difficulty: difficulty,
      generatedBy: GeneratedBy.ai,
      createdAt: DateTime.now(),
      // AI-generated lessons are not yet reviewed — flag for validation
      // until a human/validator approves (vision_next_term.md §4.3).
      validationStatus: ValidationStatus.pending,
      // Traceability edge lesson→source. Empty for ad-hoc lessons with no
      // originating source.
      sourceId: sourceId,
    );

    final createResult = await _lessonRepository.create(lesson);
    if (createResult.isFailure) {
      _logger.w(
        'Failed to persist generated lesson ${lesson.id}',
        createResult.error,
      );
      return Result.failure(createResult.error ?? 'Failed to save lesson');
    }
    return Result.success(lesson);
  }

  /// LLM block generation for [generateLesson]. A failed/unparsable LLM
  /// response is a failure, never placeholder blocks (#2743).
  Future<Result<List<LessonBlock>>> _generateLessonBlocks(
    String subjectId,
    String topicId,
    String topicTitle,
    String localeName,
    String feature,
    String? taskType,
  ) async {
    final prompt = _buildLessonPrompt(topicTitle, localeName);

    final result = await _llmService.chat(
      message: prompt,
      modelId: _modelId,
      systemPrompt: _lessonSystemPrompt(localeName),
      feature: feature,
      taskType: taskType,
    );

    if (result.isFailure || result.data == null) {
      _logger.w('LLM lesson generation failed: ${result.error}');
      return Result.failure(result.error ?? 'LLM lesson generation failed');
    }

    final blocks = _parseBlocks(result.data!, subjectId);
    if (blocks.isEmpty) {
      _logger.w('LLM lesson generation produced no blocks');
      return Result.failure('LLM lesson generation produced no blocks');
    }

    return Result.success(blocks);
  }

  List<LessonBlock> _parseBlocks(String llmResponse, String subjectId) {
    // Shared envelope decoder (architect redirect on #2540): unwraps an outer
    // fence without truncating inner ones, and a wrongly shaped wrapper is a
    // failure instead of a silent empty list.
    final itemsResult = LlmJson.decodeItems(
      llmResponse,
      itemsKey: 'blocks',
      context: 'LessonAgentService',
    );
    if (itemsResult.isFailure) {
      // Only prose that is not JSON at all may use the text fallback: a valid
      // JSON payload of the wrong shape (scalar, object without the items
      // key) must never be persisted as one raw-text block (#947). The
      // shared decoder is the single judge of "is this JSON".
      final decoded = LlmJson.decode(
        llmResponse,
        context: 'LessonAgentService',
      );
      if (decoded.isSuccess) {
        _logger.w(
          'LLM lesson JSON has an unexpected shape, not using it as text: '
          '${itemsResult.error}',
        );
        return const <LessonBlock>[];
      }
      _logger.w(
        'Failed to parse LLM lesson blocks, trying text fallback: '
        '${itemsResult.error}',
      );
      return _parseBlocksFromText(llmResponse, subjectId);
    }

    final blocksResult = LlmJson.mapItems<LessonBlock>(
      itemsResult.data!,
      context: 'LessonAgentService',
      parse: (item) => _parseBlock(item, subjectId),
    );
    // All items malformed means no blocks: the caller reports generation
    // failure instead of text-parsing the raw JSON as prose.
    return blocksResult.data ?? const <LessonBlock>[];
  }

  /// One anchored block-marker match, reused for both detection and
  /// stripping (#2744): a single optional `#`, the marker name, then a
  /// colon/whitespace/end boundary. Applied to the left-trimmed line so
  /// indented and colon-less markers (`  #slide: x`, `#slide x`) strip
  /// cleanly instead of leaking into block content. Interim bridge until
  /// structured lesson output replaces prose markers (architect redirect).
  // Branch 1: optional `#` but a colon is required (`slide: x`, `#slide: x`).
  // Branch 2: `#` required, colon optional (`#slide x`, `#slide`).
  // A bare `analogy text` line is content, not a marker.
  static final RegExp _blockMarkerPattern = RegExp(
    r'^(?:#?(slide|quiz|exercise|summary|example|visual|analogy)\s*:\s*|#(slide|quiz|exercise|summary|example|visual|analogy)(?:\s+|$))',
    caseSensitive: false,
  );

  static LessonBlockType? _blockTypeForMarker(String name) {
    switch (name.normalized) {
      case 'slide':
        return LessonBlockType.slide;
      case 'quiz':
        return LessonBlockType.quiz;
      case 'exercise':
        return LessonBlockType.exercise;
      case 'summary':
        return LessonBlockType.summary;
      case 'example':
        return LessonBlockType.example;
      case 'visual':
        return LessonBlockType.visual;
      case 'analogy':
        return LessonBlockType.analogy;
    }
    return null;
  }

  List<LessonBlock> _parseBlocksFromText(String text, String subjectId) {
    final blocks = <LessonBlock>[];
    final lines = text.split('\n');
    var order = 0;
    final buffer = StringBuffer();

    LessonBlockType? currentType;

    void flush() {
      // An empty buffer must not become an empty block (#948), and the
      // content is trimmed before the emptiness check so whitespace-only
      // segments are dropped too.
      final content = buffer.toString().trim();
      buffer.clear();
      if (currentType == null || content.isEmpty) return;
      blocks.add(LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: '',
        type: currentType,
        content: content,
        order: order++,
      ));
    }

    // Fence-only lines are markdown delimiters, not content: gluing them to
    // the first/last block contaminates it (#948).
    final fencePattern = RegExp(r'^```[\w-]*\s*$');

    for (final line in lines) {
      final leftTrimmed = line.trimLeft();
      if (fencePattern.hasMatch(leftTrimmed)) continue;
      final marker = _blockMarkerPattern.firstMatch(leftTrimmed);
      final markerType = marker == null
          ? null
          : _blockTypeForMarker(marker.group(1) ?? marker.group(2)!);
      if (marker != null && markerType != null) {
        flush();
        currentType = markerType;
        // Same match strips the marker (plus its colon/whitespace
        // separator) so detection and stripping can never drift apart.
        buffer.writeln(leftTrimmed.substring(marker.end));
      } else {
        currentType ??= LessonBlockType.text;
        buffer.writeln(line);
      }
    }

    flush();
    return blocks;
  }

  /// LLM JSON field types vary (`123` vs `"123"`, `"2"` vs `2`); each field is
  /// coerced so one badly typed value does not discard the whole block
  /// (#2540), matching the slide parser's policy (#709).
  LessonBlock? _parseBlock(dynamic item, String subjectId) {
    try {
      if (item is! Map<String, dynamic>) {
        _logger.w('Skipping malformed lesson block: $item');
        return null;
      }
      final typeStr = _coerceText(item['type']) ?? 'text';
      final type = LessonBlockType.values.firstWhere(
        (t) => t.name == typeStr.normalized,
        orElse: () => LessonBlockType.text,
      );
      return LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: '',
        type: type,
        content: _coerceText(item['content']) ?? '',
        order: _coerceOrder(item['order']) ?? 0,
        answerKey: _coerceText(item['answerKey']) ?? '',
        options: _coerceOptions(item['options']),
      );
    } catch (e) {
      _logger.w('Skipping malformed lesson block', e);
      return null;
    }
  }

  /// Coerces the LLM `options` field into a list of choice labels.
  ///
  /// The prompt asks for a JSON array; a bare string is tolerated as a
  /// single option so a badly typed field does not silently turn a
  /// multiple-choice quiz into a short-answer one. Anything else means the
  /// producer declared no options, which the UI treats as authoritative
  /// (no dash-line guessing).
  static List<String> _coerceOptions(dynamic value) {
    if (value is List) {
      return value
          .map((option) => option?.toString().trim() ?? '')
          .where((option) => option.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return [value.trim()];
    }
    return const [];
  }

  static String? _coerceText(dynamic value) {
    if (value == null) return null;
    return value is String ? value : value.toString();
  }

  static int? _coerceOrder(dynamic value) {
    if (value is num) return value.isFinite ? value.toInt() : null;
    if (value is String) {
      final parsed = int.tryParse(value) ?? double.tryParse(value);
      if (parsed is num && parsed.isFinite) return parsed.toInt();
    }
    return null;
  }

  String _buildLessonPrompt(String topicTitle, String localeName) {
    return lookupAppLocalizations(Locale(localeName)).lessonBuildPrompt(topicTitle, localeName);
  }

  String _lessonSystemPrompt(String localeName) {
    return '${lookupAppLocalizations(Locale(localeName)).lessonSystemPrompt(localeName)}\n$studyVisualGuide';
  }

  /// Generates a lesson grounded in [sourceContent] (#2743).
  ///
  /// LLM failure, empty parse and save failure all surface as
  /// `Result.failure` with the underlying cause; nothing is persisted
  /// for a failed generation.
  Future<Result<Lesson>> generateLessonFromSource({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    required String localeName,
    String feature = 'lesson_agent',
    String? taskType,
    String sourceId = '',
  }) async {
    try {
      // Bound the prompt like the sibling generators (#939): truncate oversized
      // source text instead of interpolating up to 250k chars into one call.
      var boundedSourceContent = sourceContent;
      if (sourceContent.length > maxSourceCharsPerLessonPrompt) {
        _logger.w(
          'Truncating lesson source from ${sourceContent.length} to '
          '$maxSourceCharsPerLessonPrompt chars for topic $topicId',
        );
        boundedSourceContent =
            '${sourceContent.substring(0, maxSourceCharsPerLessonPrompt)}\n...[truncated]';
      }
      final prompt = lookupAppLocalizations(Locale(localeName))
          .lessonBuildPromptFromSource(
              boundedSourceContent, topicTitle, localeName);

      final result = await _llmService.chat(
        message: prompt,
        modelId: _modelId,
        systemPrompt: _lessonSystemPrompt(localeName),
        feature: feature,
        taskType: taskType,
      );

      if (result.isFailure || result.data == null) {
        _logger.w(
          'LLM lesson generation from source failed: ${result.error}',
        );
        return Result.failure(result.error ?? 'LLM lesson generation failed');
      }

      final blocks = _parseBlocks(result.data!, subjectId);
      if (blocks.isEmpty) {
        _logger.w('LLM lesson generation from source produced no blocks');
        return Result.failure('LLM lesson generation produced no blocks');
      }

      return await _stampAndSaveLesson(
        subjectId: subjectId,
        topicId: topicId,
        topicTitle: topicTitle,
        blocks: blocks,
        sourceId: sourceId,
      );
    } catch (e) {
      _logger.w('Failed to generate lesson from source', e);
      return Result.failure(e.toString());
    }
  }
}
