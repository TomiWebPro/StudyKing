import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/clock.dart';

class _MutableClock implements Clock {
  DateTime current;

  _MutableClock(this.current);

  @override
  DateTime now() => current;
}

/// Drives the enforced flow: propose, record a UI confirmation, then consume.
bool confirmAndConsume(
  ConfirmationGate gate,
  String token,
  Map<String, dynamic> args,
) {
  expect(gate.confirm(token), isTrue,
      reason: 'a live proposal must be confirmable in the UI');
  return gate.consume(token, args);
}

void main() {
  group('ConfirmationGate', () {
    test('a proposed token is consumed exactly once for the same arguments',
        () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 30});

      expect(confirmAndConsume(gate, token, {'action': 'extend', 'extendDays': 30}),
          isTrue);
      // Single use: the second attempt with the same token must be refused.
      expect(gate.consume(token, {'action': 'extend', 'extendDays': 30}),
          isFalse);
    });

    test('a model-echoed token without UI confirmation commits nothing', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 30});

      // The model echoes the token back in the same turn without any student
      // tap in the UI: consume must refuse.
      expect(gate.consume(token, {'action': 'extend', 'extendDays': 30}),
          isFalse);

      // The refused proposal is kept, so a later real UI confirmation plus
      // retry still commits.
      expect(
          confirmAndConsume(
              gate, token, {'action': 'extend', 'extendDays': 30}),
          isTrue);
    });

    test('confirm returns false for an unknown token', () {
      final gate = ConfirmationGate();

      expect(gate.confirm('made-up'), isFalse);
      expect(gate.isUserConfirmed('made-up'), isFalse);
    });

    test('isUserConfirmed tracks the UI confirmation state', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 30});
      expect(gate.isUserConfirmed(token), isFalse);

      expect(gate.confirm(token), isTrue);
      expect(gate.isUserConfirmed(token), isTrue);
    });

    test('refuses a token when the student-confirmed arguments changed', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 30});

      expect(
          confirmAndConsume(
              gate, token, {'action': 'extend', 'extendDays': 60}),
          isFalse);
    });

    test('treats key order and integer/decimal spellings as the same proposal',
        () {
      final gate = ConfirmationGate();

      final token = gate.propose({
        'action': 'adjust_pace',
        'newTargetMinutesPerDay': 40,
        'planId': 'plan-1',
      });

      expect(
        confirmAndConsume(gate, token, {
          'planId': 'plan-1',
          'newTargetMinutesPerDay': 40.0,
          'action': ' adjust_pace ',
        }),
        isTrue,
      );
    });

    test('treats numeric strings as the numbers they denote', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 90});

      expect(
        confirmAndConsume(gate, token, {'action': 'extend', 'extendDays': '90'}),
        isTrue,
      );
    });

    test('treats decimal numeric strings like decimal numbers', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'minutes': 40.5});

      expect(confirmAndConsume(gate, token, {'minutes': ' 40.5 '}), isTrue);
    });

    test('still refuses a genuinely different numeric string', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'extendDays': 90});

      expect(gate.consume(token, {'extendDays': '91'}), isFalse);
    });

    test('ignores the confirmationToken field when fingerprinting', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 3});

      expect(
        confirmAndConsume(gate, token, {
          'action': 'extend',
          'extendDays': 3,
          'confirmationToken': token,
        }),
        isTrue,
      );
    });

    test('refuses an expired token', () {
      final clock = _MutableClock(DateTime(2026, 1, 1, 12));
      final gate = ConfirmationGate(
        clock: clock,
        ttl: const Duration(minutes: 15),
      );

      final token = gate.propose({'action': 'extend', 'extendDays': 3});
      expect(gate.confirm(token), isTrue);
      clock.current = DateTime(2026, 1, 1, 12, 16);

      expect(gate.consume(token, {'action': 'extend', 'extendDays': 3}),
          isFalse);
    });

    test('refuses an unknown token', () {
      final gate = ConfirmationGate();
      expect(gate.consume('made-up', {'action': 'extend'}), isFalse);
    });

    test('bounds pending proposals by evicting the oldest', () {
      final gate = ConfirmationGate(maxPending: 2);

      final first = gate.propose({'action': 'extend', 'extendDays': 1});
      gate.propose({'action': 'extend', 'extendDays': 2});
      gate.propose({'action': 'extend', 'extendDays': 3});

      expect(gate.confirm(first), isFalse,
          reason: 'evicted proposals can no longer be confirmed');
      expect(gate.consume(first, {'action': 'extend', 'extendDays': 1}),
          isFalse);
    });
  });
}
