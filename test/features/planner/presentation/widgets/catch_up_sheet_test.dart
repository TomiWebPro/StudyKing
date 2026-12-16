import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Future<void> _openSheet(
  WidgetTester tester,
  ValueChanged<String> onStrategy,
) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) =>
                    CatchUpSheet(daysAway: 7, onStrategy: onStrategy),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('short viewports scroll and desktop content stays bounded', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 340);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: CatchUpSheet(daysAway: 7, onStrategy: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(SingleChildScrollView)).width,
      lessThanOrEqualTo(640),
    );
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .maxScrollExtent,
      greaterThan(0),
    );
    expect(find.textContaining('7'), findsWidgets);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(find.byIcon(Icons.date_range), findsOneWidget);
    expect(find.byIcon(Icons.restart_alt), findsOneWidget);
    final button = find.byType(OutlinedButton);
    expect(
      tester.widget<OutlinedButton>(button).style!.foregroundColor!.resolve({}),
      Theme.of(tester.element(button)).colorScheme.error,
    );
  });

  group('CatchUpSheet confirmation', () {
    testWidgets('cancelling each option performs no strategy', (tester) async {
      final strategies = <String>[];
      await _openSheet(tester, strategies.add);

      for (final icon in [Icons.refresh, Icons.date_range, Icons.restart_alt]) {
        await tester.tap(find.byIcon(icon));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget, reason: '$icon');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing, reason: '$icon');
      }

      expect(strategies, isEmpty);
    });

    testWidgets('confirming each option applies its strategy', (tester) async {
      final strategies = <String>[];
      await _openSheet(tester, strategies.add);

      Future<void> tapAndConfirm(Finder confirmButton) async {
        await tester.tap(confirmButton);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      await tapAndConfirm(find.widgetWithText(TextButton, 'Redistribute'));

      // The sheet closes after each strategy, so reopen it.
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.date_range));
      await tester.pumpAndSettle();
      await tapAndConfirm(find.widgetWithText(TextButton, 'Confirm'));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.restart_alt));
      await tester.pumpAndSettle();
      await tapAndConfirm(find.widgetWithText(FilledButton, 'Regenerate Plan'));

      expect(strategies, ['redistribute:all', 'extend', 'regenerate']);
    });
  });
}
