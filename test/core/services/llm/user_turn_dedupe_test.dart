import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm/user_turn_dedupe.dart';

void main() {
  Map<String, String> msg(String role, String content) => {
    'role': role,
    'content': content,
  };

  group('withoutRepeatedUserTurn', () {
    test('removes the persisted copy of the current user turn', () {
      final history = [
        msg('user', 'earlier'),
        msg('assistant', 'reply'),
        msg('user', 'current'),
      ];

      final deduped = withoutRepeatedUserTurn(history, 'current');

      expect(deduped, [msg('user', 'earlier'), msg('assistant', 'reply')]);
    });

    test('retains an identical message from an earlier turn', () {
      final history = [
        msg('user', 'same text'),
        msg('assistant', 'first reply'),
        msg('user', 'same text'),
      ];

      final deduped = withoutRepeatedUserTurn(history, 'same text');

      expect(deduped, [
        msg('user', 'same text'),
        msg('assistant', 'first reply'),
      ]);
    });

    test(
      'keeps an earlier identical turn when applied twice (nested seams)',
      () {
        // AgentLoop dedupes before handing history to LlmService, which dedupes
        // again. The second pass must not mistake the earlier identical turn
        // for the current one.
        final history = [
          msg('user', 'same text'),
          msg('assistant', 'first reply'),
          msg('user', 'same text'),
        ];

        final once = withoutRepeatedUserTurn(history, 'same text');
        final twice = withoutRepeatedUserTurn(once, 'same text');

        expect(twice, [
          msg('user', 'same text'),
          msg('assistant', 'first reply'),
        ]);
      },
    );

    test('removes only one entry when the message was persisted twice', () {
      final history = [msg('user', 'current'), msg('user', 'current')];

      expect(withoutRepeatedUserTurn(history, 'current'), [
        msg('user', 'current'),
      ]);
    });

    test('finds the turn behind a later system message', () {
      // Exercise turns persist an evaluation system message after the
      // student answer (#861), so the current turn is not necessarily last.
      final history = [
        msg('user', 'answer'),
        msg('system', '{"type":"evaluation","score":1}'),
      ];

      expect(withoutRepeatedUserTurn(history, 'answer'), [
        msg('system', '{"type":"evaluation","score":1}'),
      ]);
    });

    test('ignores non-user roles with the same content', () {
      final history = [msg('assistant', 'current'), msg('system', 'current')];

      expect(withoutRepeatedUserTurn(history, 'current'), history);
    });

    test('returns the history unchanged when there is no match', () {
      final history = [msg('user', 'earlier'), msg('assistant', 'reply')];

      expect(withoutRepeatedUserTurn(history, 'absent'), history);
    });

    test('never mutates the input list', () {
      final history = [msg('user', 'current')];
      final copy = List<Map<String, String>>.from(history);

      withoutRepeatedUserTurn(history, 'current');

      expect(history, copy);
    });
  });
}
