import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm/model_router.dart' show LlmTaskType;
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class LessonAgentService {
  static final Logger _logger = const Logger('LessonAgentService');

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
    // zone value, exactly like IdleExecutor #575) as the default sessionId on
    // every per-call LlmTask created during this run, so the aggregation below
    // can never sweep in a concurrent tutor/prep task (#2242).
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
          if (t.id == taskId || t.sessionId != attributionId) continue;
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
  }) async {
    final lessonId = const Uuid().v4();
    final stampedBlocks = blocks
        .map((b) => b.copyWith(lessonId: lessonId))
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
    try {
      // Unwrap only an outer JSON fence. Slide content can contain its own
      // Markdown fences for plots, diagrams and formulas.
      final fenced = RegExp(
        r'^```(?:json)?\s*\n(.*)\n\s*```$',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(llmResponse.trim());
      final data = jsonDecode(fenced?[1] ?? llmResponse);
      if (data is List) {
        return data.map((item) => _parseBlock(item, subjectId)).whereType<LessonBlock>().toList();
      }
      if (data is Map && data.containsKey('blocks')) {
        return (data['blocks'] as List).map((item) => _parseBlock(item, subjectId)).whereType<LessonBlock>().toList();
      }
    } catch (e) {
      _logger.w('Failed to parse LLM lesson blocks, trying text fallback', e);
    }

    return _parseBlocksFromText(llmResponse, subjectId);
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
      if (currentType != null && buffer.isNotEmpty) {
        blocks.add(LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: currentType,
          content: buffer.toString().trim(),
          order: order++,
        ));
        buffer.clear();
      }
    }

    for (final line in lines) {
      final leftTrimmed = line.trimLeft();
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

    if (buffer.isNotEmpty && currentType != null) {
      blocks.add(LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: '',
        type: currentType,
        content: buffer.toString().trim(),
        order: order,
      ));
    }

    return blocks;
  }

  LessonBlock? _parseBlock(dynamic item, String subjectId) {
    try {
      final map = item as Map<String, dynamic>;
      final typeStr = map['type'] as String? ?? 'text';
      final type = LessonBlockType.values.firstWhere(
        (t) => t.name == typeStr,
        orElse: () => LessonBlockType.text,
      );
      return LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: '',
        type: type,
        content: map['content'] as String? ?? '',
        order: (map['order'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      _logger.w('Skipping malformed lesson block', e);
      return null;
    }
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
  }) async {
    try {
      final prompt = lookupAppLocalizations(Locale(localeName))
          .lessonBuildPromptFromSource(sourceContent, topicTitle, localeName);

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
      );
    } catch (e) {
      _logger.w('Failed to generate lesson from source', e);
      return Result.failure(e.toString());
    }
  }
}
