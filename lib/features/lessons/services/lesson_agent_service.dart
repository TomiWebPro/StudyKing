import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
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

  Future<Lesson?> generateLesson({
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

    // Snapshot task IDs before the call so we can aggregate tokens from
    // the LLM service's per-call task after it completes.
    final preRunIds = _taskManager != null
        ? Set<String>.from(_taskManager.tasks.map((t) => t.id))
        : const <String>{};

    try {
      final blocks = await _generateLessonBlocks(subjectId, topicTitle, localeName, feature, taskType);

      final lessonId = const Uuid().v4();
      final lesson = Lesson(
        id: lessonId,
        subjectId: subjectId,
        title: topicTitle,
        topicId: topicId,
        blocks: _withOwnerIds(blocks, lessonId, subjectId),
        difficulty: 3,
        generatedBy: GeneratedBy.ai,
        createdAt: DateTime.now(),
        // AI-generated lessons are not yet reviewed — flag for validation
        // until a human/validator approves (vision_next_term.md §4.3).
        validationStatus: ValidationStatus.pending,
      );

      final createResult = await _lessonRepository.create(lesson);
      if (createResult.isFailure) {
        _taskManager?.failTask(taskId, createResult.error!);
        return null;
      }

      // Aggregate tokens from the LLM-service task created during this run.
      var totalTokens = 0;
      var totalCost = 0.0;
      if (_taskManager != null) {
        for (final t in _taskManager.tasks) {
          if (preRunIds.contains(t.id) || t.id == taskId) continue;
          totalTokens += t.tokensUsed;
          totalCost += t.estimatedCost;
        }
      }
      _taskManager?.completeTask(
        taskId,
        tokensUsed: totalTokens,
        estimatedCost: totalCost,
      );
      return lesson;
    } catch (e) {
      _logger.w('Failed to generate lesson', e);
      _taskManager?.failTask(taskId, e.toString());
      return null;
    }
  }

  // Blocks are stamped with placeholder owner ids while parsing; the
  // owning Lesson id only exists once the Lesson is constructed, so
  // backfill the real lesson/subject ids before persisting (#842).
  List<LessonBlock> _withOwnerIds(
    List<LessonBlock> blocks,
    String lessonId,
    String subjectId,
  ) {
    return blocks
        .map((b) => b.copyWith(lessonId: lessonId, subjectId: subjectId))
        .toList();
  }

  Future<List<LessonBlock>> _generateLessonBlocks(
    String subjectId,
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
      return _fallbackBlocks(subjectId, topicTitle, localeName);
    }

    final blocks = _parseBlocks(result.data!, subjectId);
    if (blocks.isEmpty) {
      return _fallbackBlocks(subjectId, topicTitle, localeName);
    }

    return blocks;
  }

  List<LessonBlock> _parseBlocks(String llmResponse, String subjectId) {
    final trimmed = llmResponse.trim();
    if (trimmed.isEmpty) return const [];

    // Candidate JSON payloads, in priority order (#947):
    // 1. a fence wrapping the whole response (any language tag; greedy so
    //    slide content may itself contain Markdown fences for plots),
    // 2. any fenced block anywhere in surrounding prose,
    // 3. the first balanced JSON array/object extracted from prose.
    final candidates = <String>[];
    void addCandidate(String? value) {
      final candidate = value?.trim();
      if (candidate == null || candidate.isEmpty) return;
      if (!candidates.contains(candidate)) candidates.add(candidate);
    }

    final anchored = RegExp(
      r'^```[\w-]*\s*\n(.*)\n\s*```$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);
    addCandidate(anchored?.group(1));

    String? firstFence;
    for (final match in RegExp(
      r'```[\w-]*\s*\n(.*?)```',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(trimmed)) {
      firstFence ??= match.group(1);
      addCandidate(match.group(1));
    }

    for (final candidate in _extractBalancedJsonCandidates(trimmed)) {
      addCandidate(candidate);
    }

    Object? lastError;
    for (final candidate in candidates) {
      try {
        final data = jsonDecode(candidate);
        if (data is List) {
          return data
              .map((item) => _parseBlock(item, subjectId))
              .whereType<LessonBlock>()
              .toList();
        }
        if (data is Map && data['blocks'] is List) {
          return (data['blocks'] as List)
              .map((item) => _parseBlock(item, subjectId))
              .whereType<LessonBlock>()
              .toList();
        }
        // Valid JSON but scalar / without a blocks list: unparseable.
        // Return empty so callers use localized fallback blocks instead
        // of persisting the raw response (e.g. the literal `null`).
        _logger.w(
          'LLM lesson JSON has unexpected shape (expected a block list), using fallback',
        );
        return const [];
      } catch (e) {
        lastError = e;
        continue;
      }
    }

    // The whole response may itself be scalar JSON (`null`, `42`, ...),
    // which has no fence/brackets and so was not a candidate above.
    try {
      jsonDecode(trimmed);
      _logger.w('LLM lesson JSON is scalar/unexpected shape, using fallback');
      return const [];
    } catch (e) {
      lastError = e;
    }

    _logger.w(
      'Failed to parse LLM lesson blocks, trying text fallback',
      lastError,
    );
    // Reuse the unwrapped fence content for the text fallback (#947)
    // rather than persisting prose + fences as one raw-text block.
    final textSource = anchored?.group(1) ?? firstFence ?? llmResponse;
    return _parseBlocksFromText(textSource, subjectId);
  }

  /// Extracts balanced `[...]` / `{...}` substrings from [text], respecting
  /// JSON string literals, so prose-wrapped JSON can still be decoded.
  List<String> _extractBalancedJsonCandidates(String text) {
    final results = <String>[];
    var start = 0;
    while (start < text.length) {
      final opening = text[start];
      if (opening != '[' && opening != '{') {
        start++;
        continue;
      }
      final stack = <String>[];
      var inString = false;
      var escaped = false;
      var end = -1;
      for (var i = start; i < text.length; i++) {
        final char = text[i];
        if (inString) {
          if (escaped) {
            escaped = false;
          } else if (char == '\\') {
            escaped = true;
          } else if (char == '"') {
            inString = false;
          }
          continue;
        }
        if (char == '"') {
          inString = true;
        } else if (char == '[') {
          stack.add(']');
        } else if (char == '{') {
          stack.add('}');
        } else if (char == ']' || char == '}') {
          if (stack.isEmpty || stack.last != char) {
            end = -1;
            break;
          }
          stack.removeLast();
          if (stack.isEmpty) {
            end = i;
            break;
          }
        }
      }
      if (end >= start) {
        results.add(text.substring(start, end + 1));
        start = end + 1;
      } else {
        start++;
      }
    }
    return results;
  }

  List<LessonBlock> _parseBlocksFromText(String text, String subjectId) {
    const markerTypes = <String, LessonBlockType>{
      'slide': LessonBlockType.slide,
      'quiz': LessonBlockType.quiz,
      'exercise': LessonBlockType.exercise,
      'summary': LessonBlockType.summary,
      'example': LessonBlockType.example,
      'visual': LessonBlockType.visual,
      'analogy': LessonBlockType.analogy,
    };
    // Hash markers may omit the colon (`#slide Intro`); bare markers
    // require a colon (`slide: Intro`) as before (#948).
    final markerRe = RegExp(
      r'^(?:#(slide|quiz|exercise|summary|example|visual|analogy)(?:\s*:\s*|\s+|$)'
      r'|(slide|quiz|exercise|summary|example|visual|analogy)\s*:\s*)',
      caseSensitive: false,
    );
    final fenceRe = RegExp(r'^```[\w-]*$');

    final blocks = <LessonBlock>[];
    var order = 0;
    final buffer = StringBuffer();
    LessonBlockType? currentType;

    void flush() {
      if (currentType == null) return;
      final content = buffer.toString().trim();
      buffer.clear();
      if (content.isEmpty) return;
      blocks.add(
        LessonBlock(
          id: const Uuid().v4(),
          subjectId: subjectId,
          lessonId: '',
          type: currentType,
          content: content,
          order: order++,
        ),
      );
    }

    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      // Ignore fence-only lines so an outer ``` fence is not glued to
      // the first/last block (#948).
      if (fenceRe.hasMatch(trimmed.normalized)) continue;

      final marker = markerRe.firstMatch(trimmed);
      final markerName = marker == null
          ? null
          : (marker.group(1) ?? marker.group(2))?.normalized;
      final markerType = markerName == null ? null : markerTypes[markerName];
      if (marker != null && markerType != null) {
        flush();
        currentType = markerType;
        // Strip the marker from the trimmed line (preserving case) so
        // indented and colon-less markers do not leak into content.
        final remainder = trimmed.substring(marker.end).trim();
        if (remainder.isNotEmpty) buffer.writeln(remainder);
      } else {
        currentType ??= LessonBlockType.text;
        buffer.writeln(line);
      }
    }

    flush();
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

  List<LessonBlock> _fallbackBlocks(String subjectId, String topicTitle, String localeName) {
    final l10n = lookupAppLocalizations(Locale(localeName));
    // lessonId is a placeholder here; callers backfill the real lesson
    // id via _withOwnerIds once the Lesson exists (#842).
    return [
      LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: '',
        type: LessonBlockType.text,
        content: '${l10n.lessonFallbackTitle}: $topicTitle',
        order: 0,
      ),
      LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: '',
        type: LessonBlockType.text,
        content: l10n.lessonFallbackContent(topicTitle),
        order: 1,
      ),
    ];
  }

  String _buildLessonPrompt(String topicTitle, String localeName) {
    return lookupAppLocalizations(Locale(localeName)).lessonBuildPrompt(topicTitle, localeName);
  }

  String _lessonSystemPrompt(String localeName) {
    return '${lookupAppLocalizations(Locale(localeName)).lessonSystemPrompt(localeName)}\n$studyVisualGuide';
  }

  Future<Lesson?> generateLessonFromSource({
    required String subjectId,
    required String topicId,
    required String topicTitle,
    required String sourceContent,
    required String localeName,
    String feature = 'lesson_agent',
    String? taskType,
  }) async {
    final prompt = lookupAppLocalizations(Locale(localeName)).lessonBuildPromptFromSource(sourceContent, topicTitle, localeName);

    final result = await _llmService.chat(
      message: prompt,
      modelId: _modelId,
      systemPrompt: _lessonSystemPrompt(localeName),
      feature: feature,
      taskType: taskType,
    );

    if (result.isFailure || result.data == null) return null;

    final blocks = _parseBlocks(result.data!, subjectId);
    if (blocks.isEmpty) return null;

    final lessonId = const Uuid().v4();
    final lesson = Lesson(
      id: lessonId,
      subjectId: subjectId,
      title: topicTitle,
      topicId: topicId,
      blocks: _withOwnerIds(blocks, lessonId, subjectId),
      generatedBy: GeneratedBy.ai,
      createdAt: DateTime.now(),
      // Source-grounded lessons are AI-generated and unreviewed until
      // validated (vision_next_term.md §4.3).
      validationStatus: ValidationStatus.pending,
    );

    final createResult = await _lessonRepository.create(lesson);
    if (createResult.isFailure) return null;
    return lesson;
  }
}
