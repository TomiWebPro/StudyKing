import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/features/mentor/services/tools/add_subject_to_plan_tool.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../planner/services/planner_service_test_helpers.dart'
    show createPlannerService;
import 'test_helpers.dart';

/// Unit tests for [AddSubjectToPlanTool], mirroring the SwitchSyllabusFocusTool
/// callback + recording-stub pattern. The recording callback delegates to the
/// hand-written [FakePlannerService] so the test literally exercises
/// `PlannerService.addSubjectToPlan` with the SyllabusGoal the tool built.
void main() {
  setUpAll(() async {
    await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('AddSubjectToPlanTool', () {
    // Shared fake that records every addSubjectToPlan invocation.
    final fake = FakePlannerService(sampleLearningPlan(studentId: 'add-student'));

    // The gate every tool under test uses; each test starts a fresh one and
    // each confirmation below models the student's reply (#3708).
    late ConfirmationGate gate;

    setUp(() => gate = ConfirmationGate());

    AddSubjectToPlanTool buildTool() {
      fake.recordedAddSubjectGoals.clear();
      fake.addSubjectToPlanShouldFail = false;
      fake.addSubjectToPlanReturnNull = false;
      return AddSubjectToPlanTool(
        confirmationGate: gate,
        onAddSubject: ({required SyllabusGoal newGoal}) async {
          // Mirrors the production wiring (load existing plan -> addSubjectToPlan)
          // but the test supplies the existing plan directly.
          return fake.addSubjectToPlan(
            newGoal: newGoal,
            existingPlan: sampleLearningPlan(studentId: 'add-student'),
          );
        },
      );
    }

    test('tool name is add_subject_to_plan', () {
      final tool = buildTool();
      expect(tool.name, 'add_subject_to_plan');
    });

    test('description explains adding a new subject to an existing plan', () {
      final tool = buildTool();
      expect(tool.description, contains('existing'));
      expect(tool.description, contains('subject'));
    });

    test('parameters include subjectId (required) and optional fields', () {
      final tool = buildTool();
      final params = tool.parameters;
      expect(params['type'], 'object');
      expect(params['properties'], containsPair('subjectId', isA<Map>()));
      expect(params['properties'], containsPair('subjectTitle', isA<Map>()));
      expect(params['properties'], containsPair('targetDays', isA<Map>()));
      expect(params['properties'],
          containsPair('targetHoursPerDay', isA<Map>()));
      expect(params['properties'], containsPair('syllabusCode', isA<Map>()));
      expect(params['properties'],
          containsPair('confirmationToken', isA<Map>()));
      expect(params['required'], contains('subjectId'));
    });

    Future<Map<String, dynamic>> proposeAndConfirm(
      AddSubjectToPlanTool tool,
      Map<String, dynamic> args,
    ) async {
      final proposal = await tool.execute(args);
      expect(proposal['requiresConfirmation'], isTrue);
      expect(proposal['success'], isFalse);
      final token = proposal['confirmationToken'];
      expect(token, isA<String>());
      // The student has replied in the chat: a token is only confirmable in a
      // later student turn than the one that minted it (#3708).
      gate.beginStudentTurn();
      return tool.execute({...args, 'confirmationToken': token});
    }

    test('builds a SyllabusGoal and calls addSubjectToPlan via the callback',
        () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
        'subjectId': 'biology',
        'subjectTitle': 'Biology',
        'targetDays': 90,
        'targetHoursPerDay': 2,
        'syllabusCode': 'IB-0610',
      });

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'biology');
      expect(result['subjectTitle'], 'Biology');
      expect(result['planId'], 'add-student');
      expect(result['totalDays'], 2);
      expect(result['message'], contains('Biology'));

      // The fake PlannerService recorded the exact goal handed to
      // addSubjectToPlan.
      expect(fake.recordedAddSubjectGoals, hasLength(1));
      final goal = fake.recordedAddSubjectGoals.first;
      expect(goal.subjectId, 'biology');
      expect(goal.subjectTitle, 'Biology');
      expect(goal.targetDays, 90);
      expect(goal.targetHoursPerDay, 2);
      expect(goal.syllabusCode, 'IB-0610');
    });

    test('first call only proposes — the plan is untouched until confirmed',
        () async {
      final tool = buildTool();

      final proposal = await tool.execute({
        'subjectId': 'biology',
        'subjectTitle': 'Biology',
        'targetDays': 90,
      });

      expect(proposal['requiresConfirmation'], isTrue);
      expect(proposal['success'], isFalse);
      expect(proposal['confirmationToken'], isA<String>());
      expect(fake.recordedAddSubjectGoals, isEmpty,
          reason: 'no subject may be merged before explicit confirmation');
    });

    test('refuses a confirmation token when the proposal changed', () async {
      final tool = buildTool();

      final proposal = await tool.execute({
        'subjectId': 'biology',
        'targetDays': 90,
      });
      gate.beginStudentTurn();
      final result = await tool.execute({
        'subjectId': 'chemistry',
        'targetDays': 90,
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(result['success'], isFalse);
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('confirmation token is single-use', () async {
      final tool = buildTool();

      final proposal = await tool.execute({
        'subjectId': 'biology',
        'targetDays': 90,
      });
      final token = proposal['confirmationToken'];

      gate.beginStudentTurn();
      final first = await tool.execute({
        'subjectId': 'biology',
        'targetDays': 90,
        'confirmationToken': token,
      });
      final second = await tool.execute({
        'subjectId': 'biology',
        'targetDays': 90,
        'confirmationToken': token,
      });

      expect(first['success'], isTrue);
      expect(second['success'], isFalse);
      expect(fake.recordedAddSubjectGoals, hasLength(1));
    });

    test('a pending proposal survives a tool-registry rebuild (#1681)',
        () async {
      // The registry is rebuilt on any LLM config change; with a shared gate
      // the rebuilt tool must still be able to confirm the earlier proposal.
      fake.recordedAddSubjectGoals.clear();
      fake.addSubjectToPlanShouldFail = false;
      fake.addSubjectToPlanReturnNull = false;
      final sharedGate = gate;
      AddSubjectToPlanTool buildToolWithGate() => AddSubjectToPlanTool(
            confirmationGate: sharedGate,
            onAddSubject: ({required SyllabusGoal newGoal}) async {
              return fake.addSubjectToPlan(
                newGoal: newGoal,
                existingPlan: sampleLearningPlan(studentId: 'add-student'),
              );
            },
          );

      final firstGeneration = buildToolWithGate();
      final proposal = await firstGeneration.execute({
        'subjectId': 'biology',
        'targetDays': 90,
      });
      expect(proposal['requiresConfirmation'], isTrue);
      expect(fake.recordedAddSubjectGoals, isEmpty);

      // Simulate the provider/config rebuild recreating the tool instance.
      final rebuilt = buildToolWithGate();
      gate.beginStudentTurn();
      final confirmed = await rebuilt.execute({
        'subjectId': 'biology',
        'targetDays': 90,
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(confirmed['success'], isTrue);
      expect(fake.recordedAddSubjectGoals, hasLength(1));
    });

    test('applies defaults for targetDays and targetHoursPerDay when omitted',
        () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
        'subjectId': 'biology',
        'subjectTitle': 'Biology',
      });

      expect(result['success'], isTrue);
      expect(fake.recordedAddSubjectGoals, hasLength(1));
      expect(fake.recordedAddSubjectGoals.first.targetDays, 30);
      expect(fake.recordedAddSubjectGoals.first.targetHoursPerDay, 1);
    });

    test('tolerates string-encoded integers from the LLM', () async {
      final tool = buildTool();

      final result = await proposeAndConfirm(tool, {
        'subjectId': 'math-hl',
        'targetDays': '90',
        'targetHoursPerDay': '2',
      });

      expect(result['success'], isTrue);
      expect(fake.recordedAddSubjectGoals.first.targetDays, 90);
      expect(fake.recordedAddSubjectGoals.first.targetHoursPerDay, 2);
    });

    test('tolerates whitespace and case in subjectId via .normalized',
        () async {
      final tool = buildTool();

      final result =
          await proposeAndConfirm(tool, {'subjectId': '  Biology-HL  '});

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'biology-hl');
      expect(fake.recordedAddSubjectGoals.first.subjectId, 'biology-hl');
    });

    test('confirming succeeds when numbers are re-sent as strings', () async {
      final tool = buildTool();

      // Proposal sent with a raw-spelled id and a string-encoded integer;
      // the proposal actually displayed (and fingerprinted) is normalized.
      final proposal = await tool.execute({
        'subjectId': '  Biology-HL ',
        'targetDays': '90',
      });
      expect(proposal['requiresConfirmation'], isTrue);
      expect(proposal['proposal']['targetDays'], 90);
      expect(proposal['proposal']['targetHoursPerDay'], 1);

      // Confirmation re-sends the displayed values as proper JSON types,
      // omitting the defaulted targetHoursPerDay/subjectTitle fields.
      gate.beginStudentTurn();
      final result = await tool.execute({
        'subjectId': 'biology-hl',
        'targetDays': 90,
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(result['success'], isTrue);
      expect(fake.recordedAddSubjectGoals, hasLength(1));
      expect(fake.recordedAddSubjectGoals.first.subjectId, 'biology-hl');
      expect(fake.recordedAddSubjectGoals.first.targetDays, 90);
      expect(fake.recordedAddSubjectGoals.first.targetHoursPerDay, 1);
    });

    test('omitting a field the proposal set explicitly is rejected', () async {
      final tool = buildTool();

      final proposal = await tool.execute({
        'subjectId': 'biology',
        'targetDays': 90,
      });

      // targetDays was proposed as 90; omitting it would silently apply
      // the 30-day default, which is a different proposal.
      gate.beginStudentTurn();
      final result = await tool.execute({
        'subjectId': 'biology',
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(result['success'], isFalse);
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('returns failure when subjectId is empty', () async {
      final tool = buildTool();

      final result = await tool.execute({'subjectId': ''});

      expect(result['success'], isFalse);
      expect(result['error'], contains('subjectId'));
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('returns failure when subjectId is missing', () async {
      final tool = buildTool();

      final result = await tool.execute({'subjectTitle': 'Biology'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('subjectId'));
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('returns failure when targetDays is non-positive', () async {
      final tool = buildTool();

      final result =
          await tool.execute({'subjectId': 'bio', 'targetDays': 0});

      expect(result['success'], isFalse);
      expect(result['error'], contains('targetDays'));
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('returns failure when targetHoursPerDay is non-positive', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'subjectId': 'bio',
        'targetHoursPerDay': 0,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('targetHoursPerDay'));
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('rejects targetDays above the planner maximum of 365', () async {
      final tool = buildTool();

      final result =
          await tool.execute({'subjectId': 'bio', 'targetDays': 366});

      expect(result['success'], isFalse);
      expect(result['error'], contains('365'));
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('rejects targetHoursPerDay above a full day', () async {
      final tool = buildTool();

      final result = await tool.execute({
        'subjectId': 'bio',
        'targetHoursPerDay': 25,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('24'));
      expect(fake.recordedAddSubjectGoals, isEmpty);
    });

    test('proposal equals the applied config at the supported boundaries',
        () async {
      final tool = buildTool();

      final proposal = await tool.execute({
        'subjectId': 'bio',
        'targetDays': 365,
        'targetHoursPerDay': 24,
      });
      expect(proposal['requiresConfirmation'], isTrue);
      expect(proposal['proposal']['targetDays'], 365);
      expect(proposal['proposal']['targetHoursPerDay'], 24);
      gate.beginStudentTurn();

      // The student's confirmation arrives in a later turn (#3708).
      gate.beginStudentTurn();
      final result = await tool.execute({
        'subjectId': 'bio',
        'targetDays': 365,
        'targetHoursPerDay': 24,
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(result['success'], isTrue);
      // The planner clamps planDurationDays to 365, so a confirmed 365 is
      // applied unchanged; the proposal can no longer promise something the
      // planner would clamp or ignore.
      expect(fake.recordedAddSubjectGoals.first.targetDays, 365);
      expect(fake.recordedAddSubjectGoals.first.targetHoursPerDay, 24);
    });

    test('reports failure when planner returns Result.success(null)', () async {
      final tool = buildTool();
      fake.addSubjectToPlanReturnNull = true;

      final result = await proposeAndConfirm(tool, {
        'subjectId': 'biology',
        'subjectTitle': 'Biology',
      });

      expect(result['success'], isFalse);
      expect(result['error'],
          contains('Plan could not be generated; nothing was saved'));
      expect(result.containsKey('planId'), isFalse);
      expect(fake.recordedAddSubjectGoals, hasLength(1));
    });

    test('reports failure when planner returns a plan with an empty id',
        () async {
      final emptyIdPlan = sampleLearningPlan(studentId: '');
      final tool = AddSubjectToPlanTool(
        confirmationGate: gate,
        onAddSubject: ({required SyllabusGoal newGoal}) async =>
            // Result.success wrapping a non-null plan whose planId is ''.
            Result<PersonalLearningPlan?>.success(emptyIdPlan),
      );

      final proposal = await tool.execute({'subjectId': 'biology'});
      gate.beginStudentTurn();
      final result = await tool.execute({
        'subjectId': 'biology',
        'confirmationToken': proposal['confirmationToken'],
      });

      expect(result['success'], isFalse);
      expect(result['error'],
          contains('Plan could not be generated; nothing was saved'));
    });

    test('reports failure when addSubjectToPlan callback fails', () async {
      final tool = buildTool();
      fake.addSubjectToPlanShouldFail = true;

      final result = await proposeAndConfirm(tool, {
        'subjectId': 'biology',
        'subjectTitle': 'Biology',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('addSubjectToPlan failed'));
      // The goal reached the callback (addSubjectToPlan) before it failed.
      expect(fake.recordedAddSubjectGoals, hasLength(1));
    });

    test('duplicate subject is rejected by the production service', () async {
      // End-to-end through the mentor tool path:
      // AddSubjectToPlanTool -> onAddSubject -> PlannerService.addSubjectToPlan.
      // The service rejects a subject already in the plan instead of appending
      // it a second time and doubling its daily hours (#2126).
      final service = createPlannerService(fixedStudentId: 'add-student');
      final tool = AddSubjectToPlanTool(
        confirmationGate: gate,
        onAddSubject: ({required SyllabusGoal newGoal}) {
          final existing = sampleLearningPlan(studentId: 'add-student')
              .copyWith(
            metadata: {
              'syllabus_goals': [
                const SyllabusGoal(
                  subjectId: 'biology',
                  subjectTitle: 'Biology',
                  targetDays: 30,
                  targetHoursPerDay: 1,
                ).toJson(),
              ],
            },
          );
          return service.addSubjectToPlan(
            newGoal: newGoal,
            existingPlan: existing,
          );
        },
      );

      final result = await proposeAndConfirm(tool, {
        'subjectId': 'biology',
        'subjectTitle': 'Biology',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('already part of this plan'));
    });
  });
}
