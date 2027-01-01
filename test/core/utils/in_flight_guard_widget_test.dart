import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';

/// Minimal widget exercising [InFlightStateMixin]: the button is disabled
/// while the guarded action is pending and the action runs at most once.
class _GuardedButton extends StatefulWidget {
  const _GuardedButton({required this.onPressed});

  final Future<void> Function() onPressed;

  @override
  State<_GuardedButton> createState() => _GuardedButtonState();
}

class _GuardedButtonState extends State<_GuardedButton>
    with InFlightStateMixin<_GuardedButton> {
  static const String _actionKey = 'press';

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: isInFlight(_actionKey)
          ? null
          : () => runInFlight<void>(_actionKey, widget.onPressed),
      child: const Text('Go'),
    );
  }
}

void main() {
  group('InFlightStateMixin', () {
    testWidgets('drops a double tap and disables the button while pending',
        (tester) async {
      final gate = Completer<void>();
      var calls = 0;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: _GuardedButton(
            onPressed: () {
              calls++;
              return gate.future;
            },
          ),
        ),
      ));

      // Two taps before the first frame: the second tap re-enters the same
      // handler and must be dropped by the guard.
      await tester.tap(find.text('Go'));
      await tester.tap(find.text('Go'));
      await tester.pump();

      expect(calls, 1);
      final button = tester.widget<TextButton>(find.byType(TextButton));
      expect(button.onPressed, isNull);

      gate.complete();
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('does not rebuild after dispose while the action completes',
        (tester) async {
      final gate = Completer<void>();

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: _GuardedButton(onPressed: () => gate.future),
        ),
      ));

      await tester.tap(find.text('Go'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      gate.complete();
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}
