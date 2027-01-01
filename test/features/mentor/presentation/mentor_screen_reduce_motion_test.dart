import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider, SettingsController;
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'mentor_screen_test_helpers.dart';

/// Regression tests for the `_AnimatedMessageItem` late-field crash:
/// message items are keyed by message id, so their State survives a
/// reduce-motion toggle while the chat is open. Toggling motion ON must
/// create the animation controller (previously `LateInitializationError`
/// in build), and toggling it OFF must dispose it (previously a leaked,
/// still-ticking controller asserted on unmount).
void main() {
  group('MentorScreen - reduceMotion toggle on animated messages', () {
    Future<SettingsController> controllerWithReduceMotion(
      bool reduceMotion,
    ) async {
      final repo = FakeSettingsRepo();
      await repo.updateSettings(SettingsUpdate(reduceMotion: reduceMotion));
      return SettingsController(repo);
    }

    Future<void> setReduceMotion(WidgetTester tester, bool value) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MentorScreen)),
      );
      await container
          .read(settingsProvider.notifier)
          .updateSettings(SettingsUpdate(reduceMotion: value));
      await tester.pump();
    }

    Future<void> sendMessage(WidgetTester tester) async {
      await tester.enterText(find.byType(TextField), 'Hello motion');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('toggling reduce-motion off after opening with it on does not '
        'crash and animates the existing messages', (tester) async {
      final controller = await controllerWithReduceMotion(true);
      await tester.pumpWidget(
        buildMentorTestApp(settingsController: controller),
      );
      await tester.pumpAndSettle();

      await sendMessage(tester);
      await tester.pumpAndSettle();
      expect(find.text('Mentor response'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // true -> false: previously threw LateInitializationError reading
      // the never-initialized _animation in build.
      await setReduceMotion(tester, false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Mentor response'), findsOneWidget);
      expect(find.text('Hello motion'), findsOneWidget);
      expect(find.byType(FadeTransition), findsWidgets);

      // false -> true again, then unmount: controller must be disposed.
      await setReduceMotion(tester, true);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Mentor response'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('toggling reduce-motion on while the fade-in is still running '
        'disposes the ticking controller', (tester) async {
      final controller = await controllerWithReduceMotion(false);
      await tester.pumpWidget(
        buildMentorTestApp(settingsController: controller),
      );
      await tester.pumpAndSettle();

      await sendMessage(tester);
      // Advance only part-way through the 300ms fade-in so the ticker is
      // still active when motion is turned off.
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Hello motion'), findsOneWidget);

      await setReduceMotion(tester, true);
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Unmounting with an undisposed active ticker asserts; the toggle
      // must have disposed it.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
