import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/presentation/widgets/catch_up_sheet.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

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
    final regenerate = tester.widget<Icon>(find.byIcon(Icons.restart_alt));
    expect(
      regenerate.color,
      Theme.of(tester.element(find.byType(CatchUpSheet))).colorScheme.error,
    );
  });

  Future<List<String>> open(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.reset);
    final applied = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) =>
                    CatchUpSheet(daysAway: 3, onStrategy: applied.add),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return applied;
  }

  const choices = {
    'Redistribute across remaining days': 'redistribute:all',
    'Extend plan by 3 days': 'extend',
    'Regenerate Plan': 'regenerate',
  };

  for (final choice in choices.entries) {
    testWidgets('${choice.value} asks first and cancelling does nothing', (
      tester,
    ) async {
      final applied = await open(tester);
      await tester.tap(find.text(choice.key));
      await tester.pumpAndSettle();
      expect(applied, isEmpty, reason: 'selecting must not commit');

      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(applied, isEmpty);
      expect(find.byType(CatchUpSheet), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.bySubtype<ButtonStyleButton>(),
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(applied, [choice.value]);
      expect(find.byType(CatchUpSheet), findsNothing);
    });
  }

  testWidgets('the close button leaves without a strategy', (tester) async {
    final applied = await open(tester);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.byType(CatchUpSheet), findsNothing);
    expect(applied, isEmpty);
  });
}
