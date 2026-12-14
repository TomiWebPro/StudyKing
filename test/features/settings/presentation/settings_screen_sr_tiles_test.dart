import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('settings_sr_tiles_test_');
    Hive.init(tempDir.path);
    await Hive.openBox(HiveBoxNames.settings);
  });

  tearDownAll(() async {
    // NOTE: deliberately no Hive clear()/close() here. The screen's
    // fire-and-forget writes are issued inside the testWidgets FakeAsync
    // zone; awaiting them afterwards (clear/close) can wait forever on a
    // write whose continuations never get pumped. The temp dir is removed
    // synchronously instead, which cannot block.
    tempDir.deleteSync(recursive: true);
  });

  // NOTE: no per-test tearDown touching Hive, and tearDownAll only
  // deletes the temp dir synchronously. Async work created inside a
  // testWidgets FakeAsync zone (like the screen's fire-and-forget Hive
  // writes) can outlive the last pumped frame; awaiting it afterwards in
  // clear()/close() waits forever, while deleteSync cannot block.

  group('SettingsScreen - raw SR keys leave settingsProvider alone (#414)',
      () {
    testWidgets('selecting an SR interval keeps the provider instance',
        (tester) async {
      await pumpWithSettings(
          tester, initialSettings: SettingsBox(fontSize: 16.0));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      final notifierBefore = container.read(settingsProvider.notifier);
      final fontSizeBefore = container.read(settingsProvider).fontSize;

      await scrollToWidget(tester, find.text('Min interval'));
      await tester.tap(find.text('Min interval'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('3 Days').last);
      await tester.pumpAndSettle();


      // The bottom sheet closed and the tile shows the raw Hive value,
      // refreshed by a local rebuild...
      expect(find.text('Min interval'), findsOneWidget);
      expect(find.text('3 Days'), findsOneWidget);
      // ...while the provider behind the whole app was never reset:
      // same notifier instance, same SettingsBox values (no flash of
      // defaults, no spurious reminder re-sync).
      expect(
          identical(
              container.read(settingsProvider.notifier), notifierBefore),
          isTrue);
      expect(container.read(settingsProvider).fontSize, fontSizeBefore);
    });

    testWidgets('selecting a daily review limit keeps the provider instance',
        (tester) async {
      await pumpWithSettings(
          tester, initialSettings: SettingsBox(fontSize: 16.0));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      final notifierBefore = container.read(settingsProvider.notifier);

      await scrollToWidget(tester, find.text('Daily review limit'));
      await tester.tap(find.text('Daily review limit'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Questions: 5').last);
      await tester.pumpAndSettle();


      expect(find.text('Daily review limit'), findsOneWidget);
      expect(
          identical(
              container.read(settingsProvider.notifier), notifierBefore),
          isTrue);
      expect(container.read(settingsProvider).fontSize, 16.0);
    });
  });

  group('SettingsScreen - font-size dialog slider state (#415)', () {
    testWidgets('slider value follows the drag instead of snapping back',
        (tester) async {
      await pumpWithSettings(
          tester, initialSettings: SettingsBox(fontSize: 16.0));

      await tester.tap(find.text('Font Size'));
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      expect(slider, findsOneWidget);
      expect(tester.widget<Slider>(slider).value, 16.0);

      await tester.drag(slider, const Offset(200, 0));
      await tester.pumpAndSettle();


      // The thumb and the displayed number track the persisted size.
      final valueAfter = tester.widget<Slider>(slider).value;
      expect(valueAfter, greaterThan(16.0));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('${valueAfter.round()}'),
        ),
        findsOneWidget,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      expect(container.read(settingsProvider).fontSize, valueAfter);
    });
  });
}
