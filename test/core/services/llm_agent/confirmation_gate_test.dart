import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_agent/confirmation_gate.dart';
import 'package:studyking/core/utils/clock.dart';

class _MutableClock implements Clock {
  DateTime current;

  _MutableClock(this.current);

  @override
  DateTime now() => current;
}

/// Models the student replying in the chat: a token is only confirmable in a
/// later student turn than the one that minted it (#3708).
bool _confirmAfterStudentTurn(
  ConfirmationGate gate,
  String token,
  Map<String, dynamic> args,
) {
  gate.beginStudentTurn();
  return gate.consume(token, args);
}

void main() {
  group('ConfirmationGate', () {
    test('a proposed token is consumed exactly once for the same arguments',
        () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 30});

      expect(_confirmAfterStudentTurn(gate, token, {'action': 'extend', 'extendDays': 30}),
          isTrue);
      // Single use: the second attempt with the same token must be refused.
      expect(_confirmAfterStudentTurn(gate, token, {'action': 'extend', 'extendDays': 30}),
          isFalse);
    });

    test('refuses a token when the student-confirmed arguments changed', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 30});

      expect(_confirmAfterStudentTurn(gate, token, {'action': 'extend', 'extendDays': 60}),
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
        _confirmAfterStudentTurn(gate, token, {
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
        _confirmAfterStudentTurn(gate, token, {'action': 'extend', 'extendDays': '90'}),
        isTrue,
      );
    });

    test('treats decimal numeric strings like decimal numbers', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'minutes': 40.5});

      expect(_confirmAfterStudentTurn(gate, token, {'minutes': ' 40.5 '}), isTrue);
    });

    test('still refuses a genuinely different numeric string', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'extendDays': 90});

      expect(_confirmAfterStudentTurn(gate, token, {'extendDays': '91'}), isFalse);
    });

    test('does not collapse distinct spellings of the same value (#2218)', () {
      final gate = ConfirmationGate();

      final decimalToken = gate.propose({'planId': '1.10'});
      expect(_confirmAfterStudentTurn(gate, decimalToken, {'planId': '1.1'}), isFalse);

      final paddedToken = gate.propose({'planId': '007'});
      expect(_confirmAfterStudentTurn(gate, paddedToken, {'planId': '7'}), isFalse);

      expect(
        ConfirmationGate.fingerprint({'x': '1e3'}),
        isNot(ConfirmationGate.fingerprint({'x': 1000})),
      );
    });

    test('proposing a NaN argument does not throw (#2218)', () {
      final gate = ConfirmationGate();

      late String token;
      expect(() => token = gate.propose({'x': 'NaN'}), returnsNormally);
      expect(_confirmAfterStudentTurn(gate, token, {'x': 'NaN'}), isTrue);
    });

    test('proposing non-finite numbers does not throw (#2218)', () {
      final gate = ConfirmationGate();

      expect(
        () => gate.propose({'x': double.nan, 'y': double.infinity}),
        returnsNormally,
      );
    });

    test('ignores the confirmationToken field when fingerprinting', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 3});

      expect(
        _confirmAfterStudentTurn(gate, token, {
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
      clock.current = DateTime(2026, 1, 1, 12, 16);

      expect(_confirmAfterStudentTurn(gate, token, {'action': 'extend', 'extendDays': 3}),
          isFalse);
    });

    test('refuses an unknown token', () {
      final gate = ConfirmationGate();
      expect(_confirmAfterStudentTurn(gate, 'made-up', {'action': 'extend'}), isFalse);
    });

    test('bounds pending proposals by evicting the oldest', () {
      final gate = ConfirmationGate(maxPending: 2);

      final first = gate.propose({'action': 'extend', 'extendDays': 1});
      gate.propose({'action': 'extend', 'extendDays': 2});
      gate.propose({'action': 'extend', 'extendDays': 3});

      expect(_confirmAfterStudentTurn(gate, first, {'action': 'extend', 'extendDays': 1}),
          isFalse);
    });

    test(
        'refuses a token minted in the current student turn and keeps it '
        'for the next one (#3708)', () {
      final gate = ConfirmationGate();

      final token = gate.propose({'action': 'extend', 'extendDays': 30});

      // The model got this token from the tool result and tries to confirm
      // its own proposal in the same turn: refused, nothing is applied.
      expect(
        gate.consume(token, {'action': 'extend', 'extendDays': 30}),
        isFalse,
      );

      // The student replies (a new turn starts): the proposal is still
      // pending and can now be confirmed.
      gate.beginStudentTurn();
      expect(
        gate.consume(token, {'action': 'extend', 'extendDays': 30}),
        isTrue,
      );
    });
  });
}
