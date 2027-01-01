import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import 'mentor_screen_test_helpers.dart';

/// #239: at 2.0x on a 375px phone the welcome message is taller than the
/// message viewport. The list is `reverse: true`, so offset 0 is the visual
/// *end*: the screen used to open on the tail of the welcome with the sender
/// header off-screen. It must open at the visual start (`maxScrollExtent`)
/// while user sends still return to the newest message (offset 0).
void main() {
  Future<void> pumpAt(
    WidgetTester tester, {
    required Size size,
    Locale locale = const Locale('en'),
    double textScale = 2.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(buildMentorTestApp(locale: locale));
    await tester.pumpAndSettle();
  }

  ScrollPosition messageListPosition(WidgetTester tester) =>
      tester.widget<ListView>(find.byType(ListView)).controller!.position;

  testWidgets('welcome opens at the visual start on a 375px phone at 2.0x', (
    tester,
  ) async {
    await pumpAt(tester, size: const Size(375, 667));

    final position = messageListPosition(tester);
    // The regression only exists while the welcome is taller than the
    // viewport; maxScrollExtent > 0 proves the test would catch it.
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.pixels, position.maxScrollExtent);
  });

  testWidgets('welcome opens at the visual start at 2.0x in es too', (
    tester,
  ) async {
    await pumpAt(
      tester,
      size: const Size(375, 667),
      locale: const Locale('es'),
    );

    final position = messageListPosition(tester);
    expect(position.maxScrollExtent, greaterThan(0));
    expect(position.pixels, position.maxScrollExtent);
  });

  testWidgets('desktop keeps the welcome fully visible', (tester) async {
    await pumpAt(tester, size: const Size(1200, 800), textScale: 1.0);

    final position = messageListPosition(tester);
    expect(position.maxScrollExtent, 0);
    expect(position.pixels, 0);
  });

  testWidgets('sending a user message scrolls back to the newest message', (
    tester,
  ) async {
    await pumpAt(tester, size: const Size(375, 667));

    await tester.enterText(find.byType(TextField), 'Hello mentor');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();

    final position = messageListPosition(tester);
    expect(position.pixels, position.minScrollExtent);
  });
}
