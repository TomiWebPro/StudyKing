import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/conversation_memory.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/planner/services/llm_planner_advisor_strategy.dart';

class _FakeLlmService implements LlmService {
  _FakeLlmService(this.answer);

  final Result<String> answer;
  final List<String> prompts = [];
  final List<String> features = [];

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
    prompts.add(message);
    features.add(feature);
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

LlmPlannerAdvisorStrategy _strategy(_FakeLlmService llm) =>
    LlmPlannerAdvisorStrategy(llmService: llm, modelId: 'm');

void main() {
  test('asks the model for a plan and returns its advice', () async {
    final llm = _FakeLlmService(
      Result.success(jsonEncode({'workloadEstimate': 'Light'})),
    );

    final result = await _strategy(llm).analyzeForPlanGeneration(
      studentId: 's1',
      courseName: 'Physics',
      planDurationDays: 30,
      targetMinutesPerDay: 45,
    );

    expect(result.data!.workloadEstimate, 'Light');
    expect(llm.prompts.single, contains('Physics'));
    expect(llm.features.single, 'planner_advisor_plan_generation');
  });

  test('passes a model failure on instead of inventing advice', () async {
    final llm = _FakeLlmService(Result.failure('offline'));

    final result = await _strategy(llm).analyzeForAdaptation(
      studentId: 's1',
      currentAdherence: 0.2,
      consecutiveLowDays: 3,
      planSummary: 'summary',
    );

    expect(result.isFailure, isTrue);
    expect(result.error, contains('offline'));
  });

  test('gives no advice when the answer cannot be read', () async {
    final llm = _FakeLlmService(Result.success('not json'));

    final result = await _strategy(llm).analyzeForAdaptation(
      studentId: 's1',
      currentAdherence: 0.2,
      consecutiveLowDays: 3,
      planSummary: 'summary',
    );

    expect(result.data!.workloadEstimate, isNull);
    expect(result.data!.metadata, contains('parse_error'));
  });
}
