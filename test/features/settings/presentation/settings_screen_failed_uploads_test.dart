import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/source_model.dart';

import 'settings_screen_test_helpers.dart';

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
}
