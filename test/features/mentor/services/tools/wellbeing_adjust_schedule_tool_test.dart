import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/mentor/services/tools/wellbeing_adjust_schedule_tool.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'test_helpers.dart';

void main() {
  group('WellbeingAdjustScheduleTool', () {
    late FakePendingActionRepository pendingActions;

    setUpAll(() async {
      await AppLocalizations.delegate.load(const Locale('en'));
    });

    setUp(() => pendingActions = FakePendingActionRepository());

    WellbeingAdjustScheduleTool buildTool({
      required List<Map<String, dynamic>> receivedCalls,
      bool shouldPersistSucceed = true,
    }) {
      return WellbeingAdjustScheduleTool(
        localeName: 'en',
        proposals: fakeProposals(repository: pendingActions),
        onAdjust: ({
          required String reminderType,
          required String time,
          required bool enabled,
          String? note,
        }) async {
          receivedCalls.add({
            'reminderType': reminderType,
            'time': time,
            'enabled': enabled,
            if (note != null) 'note': note,
          });
          return shouldPersistSucceed
              ? Result.success(null)
              : Result.failure('persistence error');
        },
      );
    }

    test('sets a bedtime reminder and reports success', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);
      final l10n = lookupAppLocalizations(const Locale('en'));

      final result = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '22:00',
      });

      expect(result['success'], isTrue);
      expect(result['reminderType'], 'bedtime');
      expect(result['time'], '22:00');
      expect(
        result['message'],
        l10n.toolWellbeingReminderResult('bedtime', '22:00'),
      );
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['reminderType'], 'bedtime');
      expect(receivedCalls.first['time'], '22:00');
      expect(receivedCalls.first['enabled'], isTrue);
    });

    test('sets a break reminder and reports success', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'break',
        'time': '15:30',
      });

      expect(result['success'], isTrue);
      expect(result['reminderType'], 'break');
      expect(result['time'], '15:30');
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['reminderType'], 'break');
    });

    test('sets a pacing reminder with valid time and reports success',
        () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'pacing',
        'time': '00:30',
      });

      expect(result['success'], isTrue);
      expect(result['reminderType'], 'pacing');
      expect(result['time'], '00:30');
    });

    test('tolerates case-insensitive reminderType from the LLM', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'BEDTIME',
        'time': '22:00',
      });

      expect(result['success'], isTrue);
      expect(result['reminderType'], 'bedtime');
      expect(receivedCalls.first['reminderType'], 'bedtime');
    });

    test('tolerates whitespace in reminderType from the LLM', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': '  bedtime  ',
        'time': '22:00',
      });

      expect(result['success'], isTrue);
      expect(result['reminderType'], 'bedtime');
    });

    test('first call only proposes and never persists', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await tool.execute({
        'reminderType': 'bedtime',
        'time': '22:00',
      });

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result.containsKey('confirmationToken'), isFalse);
      expect(pendingActions.actions.keys, [result['pendingActionId']]);
      expect(result['proposal'], {
        'reminderType': 'bedtime',
        'time': '22:00',
        'enabled': true,
      });
      expect(receivedCalls, isEmpty);
    });

    test('repeating a call with an invented token persists nothing (#166)',
        () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final first = await tool.execute({
        'reminderType': 'bedtime',
        'time': '22:00',
      });
      final again = await tool.execute({
        'reminderType': 'bedtime',
        'time': '22:00',
        'confirmationToken': first['pendingActionId'],
      });

      expect(again['requiresConfirmation'], isTrue);
      expect(again['pendingActionId'], first['pendingActionId']);
      expect(receivedCalls, isEmpty);
    });

    test('an edited reminder is a proposal of its own', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final first = await tool.execute({
        'reminderType': 'break',
        'time': '15:30',
        'note': 'after math practice',
      });
      final edited = await tool.execute({
        'reminderType': 'break',
        'time': '16:30',
      });

      expect(edited['pendingActionId'], isNot(first['pendingActionId']));
      expect(
        pendingActions.actions[first['pendingActionId']]!.payload['args'],
        {
          'reminderType': 'break',
          'time': '15:30',
          'enabled': true,
          'note': 'after math practice',
        },
      );
      expect(receivedCalls, isEmpty);
    });

    test('invalid arguments never file a proposal', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await tool.execute({
        'reminderType': 'meditation',
        'time': '08:00',
      });

      expect(result['success'], isFalse);
      expect(result.containsKey('requiresConfirmation'), isFalse);
      expect(pendingActions.actions, isEmpty);
      expect(receivedCalls, isEmpty);
    });

    test('returns validation failure for an unknown reminderType', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final l10n = lookupAppLocalizations(const Locale('en'));
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await tool.execute({
        'reminderType': 'meditation',
        'time': '08:00',
      });

      expect(result['success'], isFalse);
      expect(result['message'], l10n.toolWellbeingReminderInvalidType);
      expect(receivedCalls, isEmpty);
    });

    test('returns validation failure when reminderType is missing', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final l10n = lookupAppLocalizations(const Locale('en'));
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await tool.execute({
        'time': '22:00',
      });

      expect(result['success'], isFalse);
      expect(result['message'], l10n.toolWellbeingReminderInvalidType);
      expect(receivedCalls, isEmpty);
    });

    test('returns validation failure for an invalid time format', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final l10n = lookupAppLocalizations(const Locale('en'));
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await tool.execute({
        'reminderType': 'bedtime',
        'time': '22:00:00',
      });

      expect(result['success'], isFalse);
      expect(result['message'], l10n.toolWellbeingReminderInvalidTime);
      expect(receivedCalls, isEmpty);
    });

    test('returns validation failure for 2400 without colon', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final l10n = lookupAppLocalizations(const Locale('en'));
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await tool.execute({
        'reminderType': 'bedtime',
        'time': '2400',
      });

      expect(result['success'], isFalse);
      expect(result['message'], l10n.toolWellbeingReminderInvalidTime);
    });

    test('accepts 23:59 as the latest valid time', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '23:59',
      });

      expect(result['success'], isTrue);
      expect(receivedCalls.first['time'], '23:59');
    });

    test('accepts 00:00 as the earliest valid time', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'break',
        'time': '00:00',
      });

      expect(result['success'], isTrue);
      expect(receivedCalls.first['time'], '00:00');
    });

    test('disables a reminder when enabled is false', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final l10n = lookupAppLocalizations(const Locale('en'));
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '22:00',
        'enabled': false,
      });

      expect(result['success'], isTrue);
      expect(result['message'], l10n.toolWellbeingReminderDisabled('bedtime'));
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['enabled'], isFalse);
    });

    test('does not validate time format when disabling', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': 'invalid',
        'enabled': false,
      });

      // When disabling, the callback is still called without HH:MM
      // validation: the persistence layer ignores the time on disable and
      // keeps the stored one (#2022), so a garbage value is harmless here.
      expect(result['success'], isTrue);
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['enabled'], isFalse);
    });

    test('reports failure when persistence callback fails', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final l10n = lookupAppLocalizations(const Locale('en'));
      final tool = buildTool(
        receivedCalls: receivedCalls,
        shouldPersistSucceed: false,
      );

      final result = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '22:00',
      });

      expect(result['success'], isFalse);
      expect(result['message'], l10n.toolWellbeingReminderFail);
      expect(receivedCalls, hasLength(1));
    });

    test('passes the optional note to the callback', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      await proposeAndAccept(tool, {
        'reminderType': 'break',
        'time': '15:30',
        'note': 'after math practice',
      });

      expect(receivedCalls.first['note'], 'after math practice');
    });

    test('another tool instance applies a stored proposal', () async {
      // Any change of the LLM configuration rebuilds the tools (#1681).
      final firstCalls = <Map<String, dynamic>>[];
      final secondCalls = <Map<String, dynamic>>[];
      final proposing = buildTool(receivedCalls: firstCalls);
      final applying = buildTool(receivedCalls: secondCalls);

      await proposing.execute({'reminderType': 'bedtime', 'time': '22:00'});
      final result = await applying.applyConfirmed(
        pendingActions.actions.values.single.payload['args']
            as Map<String, dynamic>,
      );

      expect(result['success'], isTrue);
      expect(firstCalls, isEmpty);
      expect(secondCalls, hasLength(1));
    });

    test('tool name and description are correct', () {
      final tool = buildTool(receivedCalls: []);
      expect(tool.name, 'wellbeing_adjust_schedule');
      expect(tool.description, contains('wellbeing'));
    });

    test('parameters include reminderType, time, enabled and note', () {
      final tool = buildTool(receivedCalls: []);
      final params = tool.parameters;
      expect(params['type'], 'object');
      expect(params['properties'], containsPair('reminderType', isA<Map>()));
      expect(params['properties'], containsPair('time', isA<Map>()));
      expect(params['properties'], containsPair('enabled', isA<Map>()));
      expect(params['properties'], containsPair('note', isA<Map>()));
      expect(params['properties'], isNot(contains('confirmationToken')));
      expect(params['required'], containsAll(['reminderType', 'time']));
      expect(params['required'], isNot(contains('enabled')));
      expect(params['required'], isNot(contains('note')));
    });

    test('reminderType enum matches validReminderTypes', () {
      final tool = buildTool(receivedCalls: []);
      final reminderTypeProp =
          tool.parameters['properties']['reminderType'] as Map;
      final enumValues = reminderTypeProp['enum'] as List<String>;
      expect(
        enumValues.toSet(),
        WellbeingAdjustScheduleTool.validReminderTypes,
      );
    });

    test('enabled defaults to true in schema', () {
      final tool = buildTool(receivedCalls: []);
      final enabledProp = tool.parameters['properties']['enabled'] as Map;
      expect(enabledProp['default'], isTrue);
    });

    // The #739 intent is tolerant coercion of `enabled`, not first-call
    // persistence: the proposal normalizes the value, and accepting it
    // persists exactly what was proposed.
    test('accepts stringified "false" for enabled without throwing (#739)',
        () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '22:00',
        'enabled': 'false',
      });

      expect(result['success'], isTrue);
      expect(receivedCalls, hasLength(1));
      expect(receivedCalls.first['enabled'], isFalse);
    });

    test('accepts numeric 0/1 for enabled without throwing (#739)', () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final off = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '22:00',
        'enabled': 0,
      });
      expect(off['success'], isTrue);
      expect(receivedCalls.last['enabled'], isFalse);

      final on = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '22:00',
        'enabled': 1,
      });
      expect(on['success'], isTrue);
      expect(receivedCalls.last['enabled'], isTrue);
    });

    test('falls back to enabled=true for an unparseable enabled value (#739)',
        () async {
      final receivedCalls = <Map<String, dynamic>>[];
      final tool = buildTool(receivedCalls: receivedCalls);

      final result = await proposeAndAccept(tool, {
        'reminderType': 'bedtime',
        'time': '22:00',
        'enabled': 'yes-please',
      });

      expect(result['success'], isTrue);
      expect(receivedCalls.first['enabled'], isTrue);
    });
  });
}
