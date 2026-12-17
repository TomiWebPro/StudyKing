import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/features/mentor/services/tools/prep_tool.dart';
import 'package:studyking/features/mentor/services/tools/refresh_mastery_tool.dart';
import 'test_helpers.dart';

void main() {
  group('RefreshMasteryTool', () {
    late FakeMasteryGraphService mastery;
    late FakeStudentIdService studentIdService;

    setUp(() {
      mastery = FakeMasteryGraphService();
      studentIdService = FakeStudentIdService('student-1');
    });

    group('tool metadata', () {
      test('name returns refresh_mastery', () {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );
        expect(tool.name, 'refresh_mastery');
      });

      test('description is not empty', () {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );
        expect(tool.description, isNotEmpty);
      });

      test('parameters has correct JSON schema shape', () {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );
        final params = tool.parameters;
        expect(params['type'], 'object');
        final props = params['properties'] as Map;
        // Student scope is never an LLM-supplied argument (#2021).
        expect(props, isEmpty);
        expect(params['required'], isEmpty);
      });

      test('estimated tokens are zero (no LLM call, #2027)', () {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );
        final estimate = tool.estimateTokens({});
        expect(estimate.input, 0);
        expect(estimate.output, 0);
        expect(estimate.total, 0);
      });

      test('cpuClass is light and needsNetwork is false', () {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );
        expect(tool.cpuClass, equals(PrepCpuClass.light));
        expect(tool.needsNetwork, isFalse);
      });

      test('prepCategory is background', () {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );
        expect(tool.prepCategory, equals(PrepCategory.background));
      });
    });

    group('execute', () {
      test('returns weak topics and at-risk counts from the mastery service',
          () async {
        final weak = <MasteryState>[
          MasteryState.initial(studentId: 'student-1', topicId: 't1')
              .copyWith(accuracy: 0.4, reviewUrgency: 0.8, readinessScore: 0.3),
          MasteryState.initial(studentId: 'student-1', topicId: 't2')
              .copyWith(accuracy: 0.2, reviewUrgency: 0.9, readinessScore: 0.1),
        ];
        final atRisk = <QuestionMasteryState>[
          QuestionMasteryState.initial(
            studentId: 'student-1',
            questionId: 'q1',
            now: DateTime.now(),
          ),
        ];
        mastery = FakeMasteryGraphService(weakTopics: weak, atRisk: atRisk);

        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );

        final result = await tool.execute({});

        expect(result['success'], isTrue);
        expect(result['studentId'], 'student-1');
        expect(result['weakTopicCount'], equals(2));
        expect(result['atRiskQuestionCount'], equals(1));
        // #2059: the payload is exactly what the description advertises -
        // counts only, with no duplicated needsReviewTopics key.
        expect(
          result.keys.toSet(),
          equals({
            'success',
            'studentId',
            'weakTopicCount',
            'atRiskQuestionCount',
          }),
        );
      });

      test('ignores an LLM-supplied studentId and reads the session student',
          () async {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );

        final result = await tool.execute({'studentId': 'other-student'});

        expect(result['success'], isTrue);
        expect(result['studentId'], 'student-1');
        expect(mastery.weakTopicStudentIds, ['student-1']);
        expect(mastery.atRiskStudentIds, ['student-1']);
        expect(mastery.weakTopicStudentIds, isNot(contains('other-student')));
        expect(mastery.atRiskStudentIds, isNot(contains('other-student')));
      });

      test('falls back to StudentIdService when studentId is omitted',
          () async {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );

        final result = await tool.execute({});
        expect(result['success'], isTrue);
        expect(result['studentId'], 'student-1');
      });

      test('degrades gracefully with no weak topics or at-risk questions',
          () async {
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );

        final result = await tool.execute({});
        expect(result['success'], isTrue);
        expect(result['weakTopicCount'], equals(0));
        expect(result['atRiskQuestionCount'], equals(0));
      });

      test('returns failure when no student ID is available', () async {
        final noIdService = FakeStudentIdService('');
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: noIdService,
        );

        final result = await tool.execute({});
        expect(result['success'], isFalse);
        expect(result['error'], contains('student id'));
        expect(mastery.weakTopicsCallCount, 0);
      });

      test('returns the id read error instead of querying as empty student',
          () async {
        final failingId =
            FakeStudentIdService('student-1', 'student box unavailable');
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: failingId,
        );

        final result = await tool.execute({});

        expect(result['success'], isFalse);
        expect(result['error'], contains('student box unavailable'));
        expect(mastery.weakTopicsCallCount, 0);
        expect(mastery.atRiskCallCount, 0);
      });
    });

    group('task manager integration', () {
      test('creates a background task and completes it', () async {
        final tm = LlmTaskManager();
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
          taskManager: tm,
        );
        await tool.execute({});
        expect(tm.tasks.any((t) => t.feature == 'mastery_refresh'), isTrue);
        expect(tm.tasks.any((t) => t.status == LlmTaskStatus.done), isTrue);
      });

      test('completes with zero tokens (light tool, no LLM call)', () async {
        final tm = LlmTaskManager();
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
          taskManager: tm,
        );
        await tool.execute({});
        final task = tm.tasks.singleWhere(
          (t) => t.feature == 'mastery_refresh',
        );
        expect(task.status, LlmTaskStatus.done);
        expect(task.tokensUsed, 0);
      });

      test(
        'fails the task instead of reporting success when a mastery read fails',
        () async {
          final tm = LlmTaskManager();
          final failing = FakeMasteryGraphService(
            weakTopicsFailure: 'mastery box unavailable',
          );
          final tool = RefreshMasteryTool(
            masteryService: failing,
            studentIdService: studentIdService,
            taskManager: tm,
          );

          final result = await tool.execute({});

          expect(result['success'], isFalse);
          expect(result['error'], contains('mastery box unavailable'));
          final task = tm.tasks.singleWhere(
            (t) => t.feature == 'mastery_refresh',
          );
          expect(task.status, LlmTaskStatus.failed);
          expect(task.tokensUsed, 0);
          expect(task.error, contains('mastery box unavailable'));
        },
      );

      test('fails the task when the at-risk read fails', () async {
        final tm = LlmTaskManager();
        final failing = FakeMasteryGraphService(
          atRiskFailure: 'at-risk read failed',
        );
        final tool = RefreshMasteryTool(
          masteryService: failing,
          studentIdService: studentIdService,
          taskManager: tm,
        );

        final result = await tool.execute({});

        expect(result['success'], isFalse);
        expect(result['error'], contains('at-risk read failed'));
        final task = tm.tasks.singleWhere(
          (t) => t.feature == 'mastery_refresh',
        );
        expect(task.status, LlmTaskStatus.failed);
      });
    });

    group('usage metering', () {
      test('does NOT record estimated tokens on the meter (no LLM call made)', () async {
        final meter = LlmUsageMeter();
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
          usageMeter: meter,
        );
        await tool.execute({});
        final byType = meter.getTotalTokensPerTaskType();
        final key = PrepCategory.background.taskTypeKey;
        // Light prep reads data only — no LLM call, so no tokens are recorded.
        expect(byType[key], isNull);
      });
    });

    group('budget enforcement', () {
      test('budget does not block light prep by default', () async {
        final meter = LlmUsageMeter();
        // Fill the background category to its cap (50000) to deny.
        meter.recordUsage(
          id: 'u1',
          feature: 'prep',
          modelId: 'gpt-4',
          inputTokens: 50000,
          outputTokens: 0,
          taskType: 'background',
        );
        final budget = PrepBudgetService(meter: meter);
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
          budgetService: budget,
        );

        // Light prep still proceeds — budget check is advisory for light tasks.
        // The tool records estimated usage but doesn't deny based on budget
        // for light tasks (they don't consume significant tokens).
        final result = await tool.execute({});
        expect(result['success'], isTrue);
      });

      test('disabled budget still allows light prep to complete', () async {
        final meter = LlmUsageMeter();
        final budget = PrepBudgetService(
          meter: meter,
          budget: const PrepBudget(enabled: false, caps: {}),
        );
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
          budgetService: budget,
        );
        final result = await tool.execute({});
        expect(result['success'], isTrue);
      });

      test(
          'a zero-estimate refresh_mastery task is not deferred by an '
          'exhausted background cap (#2027)', () async {
        final meter = LlmUsageMeter();
        meter.recordUsage(
          id: 'exhausted-background',
          feature: 'prep',
          modelId: 'gpt-4',
          inputTokens: 50000,
          outputTokens: 0,
          taskType: PrepCategory.background.taskTypeKey,
        );
        final budget = PrepBudgetService(
          meter: meter,
          budget: const PrepBudget(
            enabled: true,
            caps: {PrepCategory.background: 50000},
          ),
        );
        final tool = RefreshMasteryTool(
          masteryService: mastery,
          studentIdService: studentIdService,
        );
        final estimate = tool.estimateTokens({});
        final executor = IdleExecutor(prepBudgetService: budget);

        var ran = false;
        await executor.enqueuePrepTool(
          'refresh_mastery (preparation)',
          () async {
            ran = true;
            return tool.execute({});
          },
          requiresHeavy: tool.cpuClass != PrepCpuClass.light,
          feature: tool.prepCategory.taskTypeKey,
          taskType: tool.prepCategory.taskTypeKey,
          estimatedInputTokens: estimate.input,
          estimatedOutputTokens: estimate.output,
        );
        await executor.processNext();
        // Let the tool's async mastery reads and the task settlement finish.
        await pumpEventQueue();

        expect(ran, isTrue);
        expect(executor.queue.first.deferredReason, isNull);
        expect(executor.queue.first.isCompleted, isTrue,
            reason: 'A no-LLM task must not be deferred by an exhausted cap');

        executor.dispose();
      });
    });
  });
}
