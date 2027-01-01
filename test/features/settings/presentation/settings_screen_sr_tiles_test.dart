import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider;
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'settings_screen_test_helpers.dart';

void main() {
  setUp(() {
    fakeRepo.settings = SettingsBox();
    fakeRepo.failUpdateSettings = false;
  });

  group('SettingsScreen - SR tiles write through the typed settings channel',
      () {
    testWidgets('selecting an SR interval updates state without rebuilding the '
        'provider (#414, settings-single-typed-channel)', (tester) async {
      await pumpWithSettings(
          tester, initialSettings: SettingsBox(fontSize: 16.0));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      final notifierBefore = container.read(settingsProvider.notifier);

      await scrollToWidget(tester, find.text('Min interval'));
      await tester.tap(find.text('Min interval'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('3 days').last);
      await tester.pumpAndSettle();

      // Same notifier instance: the value flows through the controller
      // instead of invalidating the provider (no defaults flash), and the
      // tile reflects the new typed value.
      expect(
          identical(
              container.read(settingsProvider.notifier), notifierBefore),
          isTrue);
      expect(container.read(settingsProvider).srMinIntervalDays, 3);
      expect(container.read(settingsProvider).fontSize, 16.0);
      expect(find.text('Min interval'), findsOneWidget);
      expect(find.text('3 days'), findsOneWidget);
    });

    testWidgets('selecting a daily review limit persists the typed field',
        (tester) async {
      await pumpWithSettings(
          tester, initialSettings: SettingsBox(fontSize: 16.0));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );

      await scrollToWidget(tester, find.text('Daily review limit'));
      await tester.tap(find.text('Daily review limit'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Questions: 5').last);
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).srDailyReviewLimit, 5);
      expect(find.text('Daily review limit'), findsOneWidget);
      expect(find.text('Questions: 5'), findsOneWidget);
    });

    testWidgets('a failed write surfaces an error and keeps the old value',
        (tester) async {
      fakeRepo.failUpdateSettings = true;
      await pumpWithSettings(
          tester, initialSettings: SettingsBox(fontSize: 16.0));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );

      await scrollToWidget(tester, find.text('Daily review limit'));
      await tester.tap(find.text('Daily review limit'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Questions: 10').last);
      await tester.pumpAndSettle();

      expect(container.read(settingsProvider).srDailyReviewLimit,
          SettingsBox().srDailyReviewLimit);
      expect(find.byType(SnackBar), findsOneWidget);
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
