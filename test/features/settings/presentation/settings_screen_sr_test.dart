import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show spacedRepetitionEngineProvider;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox();
  });

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(SettingsScreen)));

  testWidgets(
    'changing the SR max interval updates the engine bounds without a restart',
    (tester) async {
      await pumpWithSettings(
        tester,
        initialSettings: SettingsBox(srMaxIntervalDays: 30),
      );
      final container = containerOf(tester);
      expect(
        container.read(spacedRepetitionEngineProvider).maxInterval,
        const Duration(days: 30),
      );

      await scrollToWidget(tester, find.text('Max interval'));
      await tester.tap(find.text('Max interval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('90 Days').last);
      await tester.pumpAndSettle();

      expect(fakeRepo.settings.srMaxIntervalDays, 90);
      expect(
        container.read(spacedRepetitionEngineProvider).maxInterval,
        const Duration(days: 90),
      );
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
      final container = containerOf(tester);

      await scrollToWidget(tester, find.text('Max interval'));
      await tester.tap(find.text('Max interval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('90 Days').last);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(fakeRepo.settings.srMaxIntervalDays, 30);
      expect(
        container.read(spacedRepetitionEngineProvider).maxInterval,
        const Duration(days: 30),
      );
    },
  );
}
