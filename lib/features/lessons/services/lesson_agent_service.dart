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

  /// Legacy declared-answer segment (`answer: ...`) inside quiz content.
  /// Deterministic syntax parsing of generated content, not user intent.
  static final RegExp _declaredAnswerPattern =
      RegExp(r'answer\s*:\s*(.+)', caseSensitive: false);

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
      final blocks = await _generateLessonBlocks(subjectId, topicId, topicTitle, localeName, feature, taskType);

      final lesson = Lesson(
        id: const Uuid().v4(),
        subjectId: subjectId,
        title: topicTitle,
        topicId: topicId,
        blocks: blocks,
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

  Future<List<LessonBlock>> _generateLessonBlocks(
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
      return _fallbackBlocks(subjectId, topicId, topicTitle, localeName);
    }

    final blocks = _parseBlocks(result.data!, subjectId);
    if (blocks.isEmpty) {
      return _fallbackBlocks(subjectId, topicId, topicTitle, localeName);
    }

    return blocks.map((b) => b.copyWith(lessonId: topicId)).toList();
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

  List<LessonBlock> _parseBlocksFromText(String text, String subjectId) {
    final blocks = <LessonBlock>[];
    final lines = text.split('\n');
    var order = 0;
    final buffer = StringBuffer();

    LessonBlockType? currentType;

    for (final line in lines) {
      final trimmed = line.normalized;
      if (trimmed.startsWith('#slide') || trimmed.startsWith('slide:')) {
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
        currentType = LessonBlockType.slide;
        buffer.writeln(line.replaceFirst(RegExp(r'^#?slide:\s*', caseSensitive: false), ''));
      } else if (trimmed.startsWith('#quiz') || trimmed.startsWith('quiz:')) {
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
        currentType = LessonBlockType.quiz;
        buffer.writeln(line.replaceFirst(RegExp(r'^#?quiz:\s*', caseSensitive: false), ''));
      } else if (trimmed.startsWith('#exercise') || trimmed.startsWith('exercise:')) {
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
        currentType = LessonBlockType.exercise;
        buffer.writeln(line.replaceFirst(RegExp(r'^#?exercise:\s*', caseSensitive: false), ''));
      } else if (trimmed.startsWith('#summary') || trimmed.startsWith('summary:')) {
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
        currentType = LessonBlockType.summary;
        buffer.writeln(line.replaceFirst(RegExp(r'^#?summary:\s*', caseSensitive: false), ''));
      } else if (trimmed.startsWith('#example') || trimmed.startsWith('example:')) {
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
        currentType = LessonBlockType.example;
        buffer.writeln(line.replaceFirst(RegExp(r'^#?example:\s*', caseSensitive: false), ''));
      } else if (trimmed.startsWith('#visual') || trimmed.startsWith('visual:')) {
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
        currentType = LessonBlockType.visual;
        buffer.writeln(line.replaceFirst(RegExp(r'^#?visual:\s*', caseSensitive: false), ''));
      } else if (trimmed.startsWith('#analogy') || trimmed.startsWith('analogy:')) {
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
        currentType = LessonBlockType.analogy;
        buffer.writeln(line.replaceFirst(RegExp(r'^#?analogy:\s*', caseSensitive: false), ''));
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

    // Text-fallback quizzes carry their key only as a declared
    // `answer:` segment in content; lift it into `answerKey` so the
    // generated block itself carries the key the widget grades against
    // (#500), instead of relying solely on the widget's content fallback.
    return blocks.map((b) {
      if (b.type != LessonBlockType.quiz || b.answerKey.normalized.isNotEmpty) {
        return b;
      }
      final extracted = _extractDeclaredAnswer(b.content);
      return extracted.isEmpty ? b : b.copyWith(answerKey: extracted);
    }).toList();
  }

  LessonBlock? _parseBlock(dynamic item, String subjectId) {
    try {
      final map = item as Map<String, dynamic>;
      final typeStr = map['type']?.toString() ?? 'text';
      final type = LessonBlockType.values.firstWhere(
        (t) => t.name == typeStr,
        orElse: () => LessonBlockType.text,
      );
      final rawContent = map['content']?.toString() ?? '';
      // The prompt asks for `answerKey` on quiz blocks (#500); also accept
      // the `answer`/`correctAnswer` spellings LLMs commonly emit. Coerce
      // list/number values (e.g. ["4", "four"] or 4) the same way
      // SlideDeckGenerator does, so one badly typed field cannot drop the
      // answer key (or the whole block).
      var answerKey = _coerceAnswerKey(
        map['answerKey'] ?? map['answer'] ?? map['correctAnswer'],
      );
      if (answerKey.normalized.isEmpty && type == LessonBlockType.quiz) {
        // Older generations embedded the key as a declared `answer:`
        // segment in content; lift it so the block carries its key.
        answerKey = _extractDeclaredAnswer(rawContent);
      }
      return LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: '',
        type: type,
        // Structured `options` become `- ...` lines, which is the shape
        // LessonBlockCard parses into choice chips.
        content: _contentWithOptions(rawContent, map['options']),
        order: (map['order'] as num?)?.toInt() ?? 0,
        answerKey: answerKey,
      );
    } catch (e) {
      _logger.w('Skipping malformed lesson block', e);
      return null;
    }
  }

  // LLM JSON field types vary (1.0 vs 1, ["A", "B"] vs "A||B"); coerce so
  // one badly typed field does not drop the whole block (#709 pattern,
  // mirrored from SlideDeckGenerator).
  static String _coerceAnswerKey(dynamic value) {
    if (value == null) return '';
    if (value is List) {
      return value
          .map((e) => e?.toString().trim() ?? '')
          .where((e) => e.isNotEmpty)
          .join('||');
    }
    return value.toString();
  }

  static String _extractDeclaredAnswer(String content) {
    return _declaredAnswerPattern.firstMatch(content)?.group(1)?.trim() ?? '';
  }

  static String _contentWithOptions(String content, dynamic options) {
    if (options is! List) return content;
    final existing = content.split('\n').map((line) => line.normalized).toSet();
    final buffer = StringBuffer(content);
    for (final option in options) {
      final clean = option?.toString().trim() ?? '';
      if (clean.isEmpty) continue;
      if (existing.contains('- ${clean.normalized}')) continue;
      if (buffer.isNotEmpty) buffer.write('\n');
      buffer.write('- $clean');
    }
    return buffer.toString();
  }

  List<LessonBlock> _fallbackBlocks(String subjectId, String topicId, String topicTitle, String localeName) {
    final l10n = lookupAppLocalizations(Locale(localeName));
    return [
      LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: topicId,
        type: LessonBlockType.text,
        content: '${l10n.lessonFallbackTitle}: $topicTitle',
        order: 0,
      ),
      LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: topicId,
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

    final lesson = Lesson(
      id: const Uuid().v4(),
      subjectId: subjectId,
      title: topicTitle,
      topicId: topicId,
      blocks: blocks,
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
