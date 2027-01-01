import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import 'mentor_screen_test_helpers.dart';

/// #3711: the mentor help dialog was an unscrollable Column with an
/// unbounded title Row. At the supported 2.0x text scale on a small phone
/// the content overflowed the dialog viewport (RenderFlex overflow) and the
/// capability rows below the fold were clipped and unreachable.
void main() {
  Future<void> openHelpDialog(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Size size = const Size(360, 640),
    double textScale = 2.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(buildMentorTestApp(locale: locale));
    await tester.pumpAndSettle();

    // On a phone-width app bar the help action lives in the overflow menu.
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.help_outline).last);
    await tester.pumpAndSettle();
  }

  Finder capabilityRow(IconData icon) => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byIcon(icon),
  );

  Future<void> expectAllRowsReachable(WidgetTester tester) async {
    final dialogRect = tester.getRect(find.byType(AlertDialog));
    for (final icon in <IconData>[
      Icons.trending_up,
      Icons.schedule,
      Icons.map_outlined,
      Icons.emoji_events,
      Icons.lightbulb_outline,
      Icons.notifications_outlined,
    ]) {
      final row = capabilityRow(icon);
      expect(row, findsOneWidget);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      final rowRect = tester.getRect(row);
      expect(
        dialogRect.contains(rowRect.topLeft) &&
            dialogRect.contains(rowRect.bottomRight - const Offset(1, 1)),
        isTrue,
        reason: '$icon row must be inside the dialog viewport after scrolling',
      );
      expect(row.hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  }

  testWidgets('help dialog fits without overflow and scrolls at 2.0x', (
    tester,
  ) async {
    await openHelpDialog(tester);

    expect(find.byType(AlertDialog), findsOneWidget);
    // Pre-fix this throws RenderFlex overflow for the title Row and content.
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      ),
      findsOneWidget,
    );

    await expectAllRowsReachable(tester);
  });

  testWidgets('help dialog fits without overflow and scrolls at 2.0x in es', (
    tester,
  ) async {
    await openHelpDialog(tester, locale: const Locale('es'));

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);

    await expectAllRowsReachable(tester);
  });

  testWidgets('help dialog fits without overflow at 1.0x', (tester) async {
    await openHelpDialog(tester, textScale: 1.0);

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);

    await expectAllRowsReachable(tester);
  });
}
