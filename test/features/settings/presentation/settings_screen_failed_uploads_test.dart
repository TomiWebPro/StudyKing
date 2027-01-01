import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';

import 'settings_screen_test_helpers.dart';

Source _failedSource(String id) => Source(
      id: id,
      title: 'Failed source $id',
      type: SourceType.pdf,
      processingStatus: 'failed',
    );

void main() {
  group('SettingsScreen - failed uploads tile (#611)', () {
    testWidgets('badge follows source box changes while Settings is open',
        (tester) async {
      final sourceRepository = FakeSourceRepository();
      await pumpWithSettings(tester, sourceRepository: sourceRepository);

      await scrollToWidget(tester, find.text('Failed Uploads'));
      final tile = find.widgetWithText(ListTile, 'Failed Uploads');
      expect(find.text('No failed uploads'), findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.byType(Badge)),
        findsNothing,
      );

      // An upload fails while Settings stays in the stack: the box emits a
      // change and the badge must update without reopening the screen.
      sourceRepository.failed = [
        Source(id: 's1', title: 'Broken 1', type: SourceType.pdf),
        Source(id: 's2', title: 'Broken 2', type: SourceType.pdf),
      ];
      sourceRepository.emitChange();
      await tester.pumpAndSettle();

      expect(find.text('2 sources failed to process'), findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.text('2')),
        findsOneWidget,
      );

      // Retrying the uploads clears them again.
      sourceRepository.failed = [];
      sourceRepository.emitChange();
      await tester.pumpAndSettle();

      expect(find.text('No failed uploads'), findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.byType(Badge)),
        findsNothing,
      );
    });
  });

  group('SettingsScreen - Failed Uploads tile (#1433)', () {
    testWidgets(
      'a failed read renders an error with retry instead of "No failed uploads"',
      (tester) async {
        final repo = FakeSourceRepository()
          ..failedResultOverride = Result.failure('box not open');

        await pumpWithSettings(tester, sourceRepository: repo);
        await scrollToWidget(tester, find.text('Failed Uploads'));
        await tester.pumpAndSettle();

        expect(find.text('No failed uploads'), findsNothing);
        expect(find.text("Couldn't check failed uploads"), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'retry reloads the count once the repository recovers',
      (tester) async {
        final repo = FakeSourceRepository()
          ..failedResultOverride = Result.failure('box not open');

        await pumpWithSettings(tester, sourceRepository: repo);
        await scrollToWidget(tester, find.text('Failed Uploads'));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);

        repo.failedResultOverride =
            Result.success([_failedSource('a'), _failedSource('b')]);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.text('2 sources failed to process'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
        expect(repo.getFailedCalls, 2);
      },
    );

    testWidgets(
      'a successful empty read keeps the empty state',
      (tester) async {
        final repo = FakeSourceRepository();

        await pumpWithSettings(tester, sourceRepository: repo);
        await scrollToWidget(tester, find.text('Failed Uploads'));
        await tester.pumpAndSettle();

        expect(find.text('No failed uploads'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
      },
    );
  });
}
