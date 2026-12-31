import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/mentor/services/mentor_context_builder.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';
import 'package:studyking/features/mentor/services/tools/switch_syllabus_focus_tool.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'test_helpers.dart';

/// Hand-written mutable clock (no mockito/mocktail) — AGENTS.md.
class FakeClock implements Clock {
  DateTime _now;
  FakeClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration duration) => _now = _now.add(duration);
}

void main() {
  setUpAll(() async {
    await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('SwitchSyllabusFocusTool', () {
    List<Map<String, dynamic>> receivedCalls = [];
    int clearCallCount = 0;
    late FakePendingActionRepository pendingActions;

    setUp(() => pendingActions = FakePendingActionRepository());

    const defaultGoals = [
      SyllabusGoal(subjectId: 'math-hl', subjectTitle: 'Math AA HL'),
      SyllabusGoal(subjectId: 'science', subjectTitle: 'Science'),
    ];

    SwitchSyllabusFocusTool buildTool({
      bool shouldSucceed = true,
      bool clearShouldSucceed = true,
      bool goalsShouldFail = false,
      List<SyllabusGoal> goals = defaultGoals,
    }) {
      receivedCalls = [];
      clearCallCount = 0;
      return SwitchSyllabusFocusTool(
        proposals: fakeProposals(repository: pendingActions),
        onFocusChanged: ({
          required String subjectId,
          String? subjectTitle,
          int? days,
        }) async {
          receivedCalls.add({
            'subjectId': subjectId,
            'subjectTitle': subjectTitle,
            'days': days,
          });
          return shouldSucceed
              ? Result.success(null)
              : Result.failure('focus service unavailable');
        },
        onClearFocus: () async {
          clearCallCount++;
          return clearShouldSucceed
              ? Result.success(null)
              : Result.failure('focus clear unavailable');
        },
        loadSyllabusGoals: () async => goalsShouldFail
            ? Result.failure('plan store unavailable')
            : Result.success(goals),
      );
    }

    test('tool name is switch_syllabus_focus', () {
      final tool = buildTool();
      expect(tool.name, 'switch_syllabus_focus');
    });

    test('description mentions focus switching and clearing', () {
      final tool = buildTool();
      expect(tool.description, contains('focus'));
      expect(tool.description, contains('switch'));
      expect(tool.description, contains('clear'));
    });

    test('parameters expose action (required) plus subjectId/title/days', () {
      final tool = buildTool();
      final params = tool.parameters;
      expect(params['type'], 'object');
      final properties = params['properties'] as Map;
      expect(properties, containsPair('action', isA<Map>()));
      expect((properties['action'] as Map)['enum'],
          [SwitchSyllabusFocusTool.setAction, SwitchSyllabusFocusTool.clearAction]);
      expect(properties, containsPair('subjectId', isA<Map>()));
      expect(properties, containsPair('subjectTitle', isA<Map>()));
      expect(properties, containsPair('days', isA<Map>()));
      expect(params['required'], contains('action'));
      expect(params['required'], isNot(contains('subjectTitle')));
      expect(params['required'], isNot(contains('days')));
    });

    test('only proposes a change of focus, however often it is called (#166)',
        () async {
      final tool = buildTool();

      final first = await tool.execute({'subjectId': 'math-hl', 'days': 14});
      final again = await tool.execute({
        'subjectId': 'MATH-HL',
        'days': '14',
        'confirmed': true,
      });
      final clear = await tool.execute({'action': 'clear'});

      expect(first['success'], isFalse);
      expect(first['requiresConfirmation'], isTrue);
      expect(again['pendingActionId'], first['pendingActionId']);
      expect(clear['requiresConfirmation'], isTrue);
      expect(pendingActions.actions, hasLength(2));
      expect(
        pendingActions.actions[first['pendingActionId']]!.topicTitle,
        'Math AA HL',
      );
      expect(receivedCalls, isEmpty);
      expect(clearCallCount, 0);
    });

    test('calls onFocusChanged with subjectId and title on valid input', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'math-hl',
        'subjectTitle': 'Math AA HL',
        'days': 14,
      });

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'math-hl');
      expect(result['subjectTitle'], 'Math AA HL');
      expect(result['days'], 14);
      expect(result['message'], contains('Math AA HL'));
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['subjectId'], 'math-hl');
      expect(receivedCalls.first['subjectTitle'], 'Math AA HL');
      expect(receivedCalls.first['days'], 14);
    });

    test('accepts integer days value', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'science',
        'subjectTitle': 'Science',
        'days': 21,
      });

      expect(result['success'], isTrue);
      expect(result['days'], 21);
      expect(receivedCalls.first['days'], 21);
    });

    test('tolerates string-encoded integer days from the LLM', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'math-hl',
        'subjectTitle': 'Math AA HL',
        'days': '30',
      });

      expect(result['success'], isTrue);
      expect(result['days'], 30);
      expect(receivedCalls.first['days'], 30);
    });

    test('omits days when not provided (indefinite focus)', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'science',
      });

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'science');
      expect(result.containsKey('days'), isFalse);
      expect(receivedCalls.first['days'], isNull);
    });

    test('tolerates whitespace and case in subjectId via .normalized', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': '  MATH-HL  ',
        'subjectTitle': 'Math AA HL',
      });

      expect(result['success'], isTrue);
      expect(result['subjectId'], 'math-hl');
      expect(receivedCalls.first['subjectId'], 'math-hl');
    });

    test('stores the goal canonical id when goal ids differ only by case',
        () async {
      final tool = buildTool(
        goals: const [SyllabusGoal(subjectId: 'Math-HL', subjectTitle: 'Math')],
      );

      final result = await proposeAndAccept(tool, {'subjectId': 'math-hl'});

      expect(result['success'], isTrue);
      expect(receivedCalls.first['subjectId'], 'Math-HL');
    });

    // #2506: a hallucinated subjectId must never become the active focus.
    test('rejects an unknown subjectId and lists the valid ids', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'astrology-hl',
        'subjectTitle': 'Astrology',
      });

      expect(result['success'], isFalse);
      expect(result['code'], 'unknown_subject_id');
      expect(result['subjectId'], 'astrology-hl');
      expect(result['validSubjectIds'], ['math-hl', 'science']);
      expect(result['error'], contains('astrology-hl'));
      expect(result['error'], contains('math-hl'));
      expect(result['error'], contains('science'));
      expect(receivedCalls, isEmpty);
    });

    test('rejects any subjectId when no syllabus goals are configured',
        () async {
      final tool = buildTool(goals: const []);

      final result = await proposeAndAccept(tool, {'subjectId': 'math-hl'});

      expect(result['success'], isFalse);
      expect(result['code'], 'unknown_subject_id');
      expect(result['validSubjectIds'], isEmpty);
      expect(result['error'], contains('study plan'));
      expect(receivedCalls, isEmpty);
    });

    test('returns a structured error when syllabus goals cannot be loaded',
        () async {
      final tool = buildTool(goalsShouldFail: true);

      final result = await proposeAndAccept(tool, {'subjectId': 'math-hl'});

      expect(result['success'], isFalse);
      expect(result['error'], contains('plan store unavailable'));
      expect(result['subjectId'], 'math-hl');
      expect(receivedCalls, isEmpty);
    });

    // #2506: clear is the only way to remove an indefinite focus.
    test('clear action clears the focus without requiring subjectId',
        () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {'action': 'clear'});

      expect(result['success'], isTrue);
      expect(result['action'], 'clear');
      expect(result['message'], contains('cleared'));
      expect(clearCallCount, 1);
      expect(receivedCalls, isEmpty);
    });

    test('clear action reports a failure from onClearFocus', () async {
      final tool = buildTool(clearShouldSucceed: false);

      final result = await proposeAndAccept(tool, {'action': 'clear'});

      expect(result['success'], isFalse);
      expect(result['action'], 'clear');
      expect(result['error'], contains('focus clear unavailable'));
    });

    test('rejects an unknown action', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'action': 'toggle',
        'subjectId': 'math-hl',
      });

      expect(result['success'], isFalse);
      expect(result['validActions'],
          [SwitchSyllabusFocusTool.setAction, SwitchSyllabusFocusTool.clearAction]);
      expect(receivedCalls, isEmpty);
      expect(clearCallCount, 0);
    });

    test('returns failure when subjectId is empty', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': '',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('subjectId'));
      expect(receivedCalls, isEmpty);
    });

    test('returns failure when subjectId is missing', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectTitle': 'Math',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('subjectId'));
      expect(receivedCalls, isEmpty);
    });

    test('returns failure when days is non-positive', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'math-hl',
        'days': 0,
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('days'));
      expect(receivedCalls, isEmpty);
    });

    test('returns failure when days is negative', () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'math-hl',
        'days': -5,
      });

      expect(result['success'], isFalse);
      expect(receivedCalls, isEmpty);
    });

    // #1048: unbounded LLM days are clamped and the reported
    // duration is the effective (stored) one.
    test('clamps days above the maximum and reports the clamped value',
        () async {
      final tool = buildTool();

      final result = await proposeAndAccept(tool, {
        'subjectId': 'math-hl',
        'subjectTitle': 'Math AA HL',
        'days': 100000,
      });

      expect(result['success'], isTrue);
      expect(result['days'], SyllabusFocusService.maxFocusDays);
      expect(result['message'],
          contains('for ${SyllabusFocusService.maxFocusDays} days'));
      expect(receivedCalls.first['days'],
          SyllabusFocusService.maxFocusDays);
    });

    test('reports failure when onFocusChanged callback fails', () async {
      final tool = buildTool(shouldSucceed: false);

      final result = await proposeAndAccept(tool, {
        'subjectId': 'math-hl',
      });

      expect(result['success'], isFalse);
      expect(result['error'], contains('focus service unavailable'));
      expect(receivedCalls, hasLength(1));
    });
  });

  // ---------------------------------------------------------------------------
  // Integration: MentorContextBuilder honors explicit syllabus focus over
  // implicit resolution (Vision Next-Term §3.1 / scenario_multisubject_juggling).
  // ---------------------------------------------------------------------------
  group('MentorContextBuilder syllabus focus', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    final goals = [
      SyllabusGoal(subjectId: 'subj1', subjectTitle: 'Math'),
      SyllabusGoal(subjectId: 'subj2', subjectTitle: 'Science'),
    ];

    late SyllabusFocusService focusService;
    late MentorContextBuilder cx;

    setUp(() {
      focusService = SyllabusFocusService();
      cx = MentorContextBuilder(
        progressTracker: FakeStudyProgressTracker(l10n),
        masteryService: FakeMasteryGraphService(),
        plannerService: FakePlannerService(),
        sessionRepository: FakeSessionRepository(),
        localeName: 'en',
        focusService: focusService,
      );
    });

    SwitchSyllabusFocusTool buildWiredTool() {
      return SwitchSyllabusFocusTool(
        proposals: fakeProposals(),
        onFocusChanged: ({
          required String subjectId,
          String? subjectTitle,
          int? days,
        }) async {
          focusService.setFocus(subjectId, subjectTitle: subjectTitle, days: days);
          return Result.success(null);
        },
        onClearFocus: () async {
          focusService.clearFocus();
          return Result.success(null);
        },
        loadSyllabusGoals: () async => Result.success(goals),
      );
    }

    test('sets active syllabus via tool callback', () async {
      final tool = buildWiredTool();

      final result = await proposeAndAccept(tool, {'subjectId': 'subj2'});

      expect(result['success'], isTrue);
      // The named behavior: the tool delegates to the focus-service callback.
      // This fails if SwitchSyllabusFocusTool stops invoking onFocusChanged.
      expect(focusService.hasFocus, isTrue);
      expect(focusService.subjectId, 'subj2');
    });

    test('clear action is wired to clearFocus', () async {
      final tool = buildWiredTool();
      focusService.setFocus('subj2', subjectTitle: 'Science');
      expect(focusService.hasFocus, isTrue);

      final result = await proposeAndAccept(tool, {'action': 'clear'});

      expect(result['success'], isTrue);
      expect(focusService.hasFocus, isFalse);
    });

    test('explicit focus overrides implicit upcoming-lesson resolution', () {
      final upcoming = [
        Session(
          id: 's1',
          studentId: 'student-1',
          subjectId: 'subj1',
          startTime: DateTime.now().add(const Duration(days: 1)),
        ),
      ];

      // Without focus: implicit resolution picks Math (upcoming lesson).
      cx.buildSyllabusContext(goals, upcoming, l10n);
      expect(cx.currentSyllabusContext, contains('Math'));

      // Set explicit focus to Science → override wins.
      focusService.setFocus('subj2', subjectTitle: 'Science');
      cx.buildSyllabusContext(goals, upcoming, l10n);
      expect(cx.currentSyllabusContext, contains('Science'));
      expect(cx.currentSyllabusContext, isNot(contains('Math')));
    });

    test('clearing focus reverts to implicit resolution', () {
      final upcoming = [
        Session(
          id: 's1',
          studentId: 'student-1',
          subjectId: 'subj1',
          startTime: DateTime.now().add(const Duration(days: 1)),
        ),
      ];

      focusService.setFocus('subj2', subjectTitle: 'Science');
      cx.buildSyllabusContext(goals, upcoming, l10n);
      expect(cx.currentSyllabusContext, contains('Science'));

      focusService.clearFocus();
      cx.buildSyllabusContext(goals, upcoming, l10n);
      expect(cx.currentSyllabusContext, contains('Math'));
    });

    test('no focus falls back to implicit single-goal resolution', () {
      final singleGoal = [SyllabusGoal(subjectId: 'subj1', subjectTitle: 'Math')];
      cx.buildSyllabusContext(singleGoal, [], l10n);
      expect(cx.currentSyllabusContext, contains('Math'));
    });

    test('focus matching an absent subjectId is cleared, not swapped for the first goal',
        () {
      // Focus on a subjectId that is not in goals → the stale focus must be
      // cleared and never presented as the active syllabus (#1260).
      focusService.setFocus('nonexistent', subjectTitle: 'History');
      cx.buildSyllabusContext(goals, [], l10n);
      expect(cx.currentSyllabusContext, contains(l10n.mentorContextSyllabusGoals));
      expect(cx.currentSyllabusContext, isNot(contains('Active syllabus')));
      expect(cx.currentSyllabusContext, isNot(contains('History')));
      expect(focusService.hasFocus, isFalse);
    });

    // #1048: expired focus days are no longer reported active — the
    // context builder falls back to implicit resolution.
    test('expired focus no longer overrides implicit resolution', () {
      final clock = FakeClock(DateTime(2026, 9, 1, 9));
      final expiringFocus = SyllabusFocusService(clock: clock)
        ..setFocus('subj2', subjectTitle: 'Science', days: 1);
      final expiringCx = MentorContextBuilder(
        progressTracker: FakeStudyProgressTracker(l10n),
        masteryService: FakeMasteryGraphService(),
        plannerService: FakePlannerService(),
        sessionRepository: FakeSessionRepository(),
        localeName: 'en',
        focusService: expiringFocus,
      );
      final upcoming = [
        Session(
          id: 's1',
          studentId: 'student-1',
          subjectId: 'subj1',
          startTime: DateTime.now().add(const Duration(days: 1)),
        ),
      ];

      expiringCx.buildSyllabusContext(goals, upcoming, l10n);
      expect(expiringCx.currentSyllabusContext, contains('Science'));

      clock.advance(const Duration(days: 2));
      expect(expiringFocus.hasFocus, isFalse);
      expiringCx.buildSyllabusContext(goals, upcoming, l10n);
      expect(expiringCx.currentSyllabusContext, contains('Math'));
      expect(expiringCx.currentSyllabusContext, isNot(contains('Science')));
    });
  });
}
