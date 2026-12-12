import 'package:flutter/material.dart';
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
    final button = find.byType(OutlinedButton);
    expect(
      tester.widget<OutlinedButton>(button).style!.foregroundColor!.resolve({}),
      Theme.of(tester.element(button)).colorScheme.error,
    );
  });
}
