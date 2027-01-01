import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/settings_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';

import 'settings_screen_test_helpers.dart';

/// The Daily Study Cap label must show the number the overwork guard
/// actually enforces: both read the same persisted key, but the guard uses
/// the tolerant [SettingsService] reader while the screen used to read the
/// raw box value as `int` (non-int values silently became 0 = "No limit").
void main() {
  late Directory hiveDir;
  late Box box;

  setUp(() async {
    fakeRepo.settings = SettingsBox();
    fakeRepo.failUpdateSettings = false;
    fakeRepo.failAuxiliaryWrite = false;
    fakeRepo.failAuxiliaryRead = false;
    fakeRepo.auxiliaryValues.clear();
    hiveDir = await Directory.systemTemp.createTemp('settings_daily_cap_');
    Hive.init(hiveDir.path);
    box = await Hive.openBox(HiveBoxNames.settings);
  });

  tearDown(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  Future<void> pumpToDailyCap(WidgetTester tester) async {
    await pumpWithSettings(tester);
    await scrollToWidget(tester, find.text('Daily Study Cap'));
  }

  Finder dailyCapTile() => find.widgetWithText(ListTile, 'Daily Study Cap');

  void expectTileShows(WidgetTester tester, String text) {
    expect(dailyCapTile(), findsOneWidget);
    expect(
      find.descendant(of: dailyCapTile(), matching: find.text(text)),
      findsOneWidget,
      reason: 'Daily Study Cap tile should show "$text"',
    );
  }

  testWidgets('a second option tap never closes the settings (#4094)', (tester) async {
    await pumpWithSettings(tester);
    await scrollToWidget(tester, find.text('Daily Study Cap'));
    await tester.tap(find.text('Daily Study Cap'));
    await tester.pumpAndSettle();
    final gate = Completer<void>();
    fakeRepo.writeGate = gate;
    addTearDown(() => fakeRepo.writeGate = null);

    await tester.tap(find.text('30 minutes').last);
    await tester.pump();
    await tester.tap(find.text('60 minutes').last);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('double stored cap is shown, not "No limit"', (tester) async {
    await tester.runAsync(() => box.put('dailyCapMinutes', 60.0));

    expect(SettingsService.getDailyCapMinutes(), 60);

    await pumpToDailyCap(tester);

    expectTileShows(tester, '60 minutes');
    expect(
      find.descendant(of: dailyCapTile(), matching: find.text('No limit')),
      findsNothing,
    );
  });

  testWidgets('unreadable stored cap shows the conservative cap', (tester) async {
    await tester.runAsync(() => box.put('dailyCapMinutes', 'garbage'));

    expect(
      SettingsService.getDailyCapMinutes(),
      SettingsService.conservativeDailyCapMinutes,
    );

    await pumpToDailyCap(tester);

    expectTileShows(
      tester,
      '${SettingsService.conservativeDailyCapMinutes} minutes',
    );
    expect(
      find.descendant(of: dailyCapTile(), matching: find.text('No limit')),
      findsNothing,
    );
  });
}
