import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'settings_screen_test_helpers.dart';

// Adapted to master's closure-wired providers: SR bounds are read live
// from the settings state by the practice/flashcard services, so the
// screen-level contract is that the persisted settings value changes
// (and a failed write surfaces an error, keeping the previous value).
void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox();
  });

  testWidgets(
    'changing the SR max interval persists through the settings chain',
    (tester) async {
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(srMaxIntervalDays: 30),
      );

      await scrollToWidget(tester, find.text('Max interval'));
      await tester.tap(find.text('Max interval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('90 Days').last);
      await tester.pumpAndSettle();

      expect(fakeRepo.settings.srMaxIntervalDays, 90);
    },
  );

  testWidgets(
    'a failed SR write surfaces an error and keeps the previous value',
    (tester) async {
      fakeRepo.setFailUpdateSettings(true);
      addTearDown(() => fakeRepo.setFailUpdateSettings(false));
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(srMaxIntervalDays: 30),
      );

      await scrollToWidget(tester, find.text('Max interval'));
      await tester.tap(find.text('Max interval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('90 Days').last);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(fakeRepo.settings.srMaxIntervalDays, 30);
    },
  );
}
