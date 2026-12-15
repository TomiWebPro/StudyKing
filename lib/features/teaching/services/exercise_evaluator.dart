import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/constants/llm_defaults.dart' show evaluationPromptTemplate;
import '../data/models/evaluation_result.dart';

/// Strips an outer markdown code fence (``` or ```json) from an LLM
/// response, mirroring LessonRecapService._parseRecapJson, so a fenced
/// but otherwise valid JSON reply is not rejected as unevaluable.
String stripOuterMarkdownFence(String response) {
  var cleaned = response.trim();
  if (cleaned.startsWith('```')) {
    cleaned = cleaned.replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '');
    final end = cleaned.lastIndexOf('```');
    if (end != -1) cleaned = cleaned.substring(0, end);
    cleaned = cleaned.trim();
  }
  return cleaned;
}

class ExerciseEvaluator {
  static final Logger _logger = const Logger('ExerciseEvaluator');

  final LlmService _llmService;
  final String _modelId;
  final String _localeName;

  ExerciseEvaluator({
    required LlmService llmService,
    required String modelId,
    required String localeName,
  })  : _llmService = llmService,
      _modelId = modelId,
      _localeName = localeName;

  String get _defaultSystemPrompt =>
      lookupAppLocalizations(Locale(_localeName)).evaluatorSystemPrompt;

  String _buildPrompt({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
  }) {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    return evaluationPromptTemplate(
      l10n: l10n,
      subjectId: subjectId,
      topicTitle: topicTitle,
      question: question,
      studentAnswer: studentAnswer,
    );
  }

  Future<Result<EvaluationResult>> evaluate({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
    String? systemPrompt,
    String? userPrompt,
  }) async {
    try {
      final effectiveSystemPrompt = systemPrompt ?? _defaultSystemPrompt;
      final effectiveUserPrompt = userPrompt ??
          _buildPrompt(
            question: question,
            studentAnswer: studentAnswer,
            subjectId: subjectId,
            topicTitle: topicTitle,
          );

      final result = await _llmService.chat(
        message: effectiveUserPrompt,
        modelId: _modelId,
        systemPrompt: effectiveSystemPrompt,
        feature: 'teaching_evaluation',
      );
      if (result.isFailure) {
        final l10n = lookupAppLocalizations(Locale(_localeName));
        final errorMsg = result.error ?? l10n.couldNotEvaluateAnswer;
        _logger.w('Exercise evaluation LLM call failed: $errorMsg');
        return Result.failure(errorMsg);
      }
      final response = result.data!;

      if (response.isEmpty) {
        final l10n = lookupAppLocalizations(Locale(_localeName));
        final msg = l10n.couldNotEvaluateAnswer;
        _logger.w('Exercise evaluation returned empty response');
        return Result.failure(msg);
      }

      try {
        final json = jsonDecode(stripOuterMarkdownFence(response)) as Map<String, dynamic>;
        return Result.success(EvaluationResult.fromJson(json));
      } catch (e, st) {
        _logger.w('Failed to parse evaluation response', e, st);
        final l10n = lookupAppLocalizations(Locale(_localeName));
        return Result.failure(l10n.couldNotEvaluateAnswer);
      }
    } catch (e, st) {
      _logger.w('Unexpected error during exercise evaluation', e, st);
      return Result.failure(e.toString());
    }
  }
}
