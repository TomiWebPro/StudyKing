import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/main.dart' show MainScreen;

import 'helpers/fakes.dart';
import 'helpers/main_screen_harness.dart';

/// Hive-backed settings-box tests split out of [main_screen_test.dart] so the
/// widget test stays Hive-free (#1644). The settings box lifecycle lives
/// here, with teardown, and everything else is faked.
void main() {
  late String hivePath;

  setUpAll(() async {
    hivePath = Directory.systemTemp.createTempSync('main_screen_hive_').path;
    Hive.init(hivePath);
    HiveInitializer.registerAdapters();
  });

  // Each test starts from a clean box set: the dispose-race test leaves the
  // settings box open with writes in flight, and closing it from inside a
  // later test's fake-async zone can deadlock.
  setUp(() async {
    await Hive.close();
  });

  tearDownAll(() async {
    await Hive.close();
    if (hivePath.isNotEmpty) {
      await Directory(hivePath).delete(recursive: true);
    }
  });

  Future<void> pumpAndSettleSafe(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets(
    'closed settings box does not abort later first-launch checks (#2272)',
    (tester) async {
      if (Hive.isBoxOpen(HiveBoxNames.settings)) {
        await tester.runAsync(
          () => Hive.box(HiveBoxNames.settings).close(),
        );
      }
      expect(Hive.isBoxOpen(HiveBoxNames.settings), isFalse);

      final recordingTutorRepo = RecordingTutorSessionRepository();

      await tester.pumpWidget(
        buildMainScreenApp(
          databaseService: fakeDatabaseService(
            tutorSessionRepository: recordingTutorRepo,
          ),
          onboardingService: OnboardingService(
            storage: InMemoryOnboardingStorage({
              OnboardingService.onboardingKey: true,
            }),
          ),
          // Never opens the settings box, keeping it closed for the
          // whole first-launch check.
          settingsRepository: FakeSettingsRepository(),
        ),
      );
      await pumpAndSettleSafe(tester);
      await tester.pump(const Duration(milliseconds: 100));

      // The orphaned-session check (which runs after the guarded
      // banner read) still executed, and nothing threw.
      expect(recordingTutorRepo.getActiveSessionsCalls, greaterThan(0));
      // The read is student-scoped: the current student id is passed
      // through instead of scanning every profile's sessions (#2659).
      expect(recordingTutorRepo.lastActiveSessionsStudentId, isNotEmpty);
      expect(find.byType(ApiKeyBanner), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'banner dismissal with a closed settings box does not throw (#2272)',
    (tester) async {
      // Open the settings box with the banner-dismissal keys cleared
      // so the API-key banner is shown on first launch.
      await tester.runAsync(() async {
        final box = Hive.isBoxOpen(HiveBoxNames.settings)
            ? Hive.box(HiveBoxNames.settings)
            : await Hive.openBox<dynamic>(HiveBoxNames.settings);
        await box.delete('apiKeyBannerPermanentlyDismissed');
        await box.delete('apiKeyBannerDismissedTime');
      });

      await tester.pumpWidget(
        buildMainScreenApp(
          onboardingService: OnboardingService(
            storage: InMemoryOnboardingStorage({
              OnboardingService.onboardingKey: true,
            }),
          ),
        ),
      );
      await pumpAndSettleSafe(tester);

      expect(find.byType(ApiKeyBanner), findsOneWidget);

      // Close the box, then dismiss: the tap handler must guard the
      // box, hide the banner, and log instead of throwing.
      await tester.runAsync(
        () => Hive.box(HiveBoxNames.settings).close(),
      );
      expect(Hive.isBoxOpen(HiveBoxNames.settings), isFalse);

      await tester.tap(
        find.descendant(
          of: find.byType(ApiKeyBanner),
          matching: find.text('Dismiss'),
        ),
      );
      await tester.pump();

      expect(find.byType(ApiKeyBanner), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'API key banner follows the live key: shows when absent, hides after save (#994)',
    (tester) async {
      // Start from no persisted banner dismissal so the banner is
      // eligible, and onboarding already completed so no dialog covers
      // the shell.
      await tester.runAsync(() async {
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.delete('apiKeyBannerPermanentlyDismissed');
        await box.delete('apiKeyBannerDismissedTime');
      });

      await tester.pumpWidget(
        buildMainScreenApp(
          onboardingService: OnboardingService(
            storage: InMemoryOnboardingStorage({
              OnboardingService.onboardingKey: true,
            }),
          ),
        ),
      );
      await pumpAndSettleSafe(tester);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Empty key (provider default) -> banner visible.
      expect(find.byType(ApiKeyBanner), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MainScreen)),
        listen: false,
      );

      // Saving a key (as ApiConfigScreen does) hides it without any
      // manual dismissal.
      container.read(apiKeyProvider.notifier).state =
          const ApiCredential('saved-key');
      await tester.pump();
      expect(find.byType(ApiKeyBanner), findsNothing);

      // Removing the key brings it back: visibility is derived live.
      container.read(apiKeyProvider.notifier).state = const ApiCredential('');
      await tester.pump();
      expect(find.byType(ApiKeyBanner), findsOneWidget);
    },
  );
  // Runs LAST on purpose: it leaves the settings box open with the app's
  // async chain in flight, which contaminates a following test's fake-async
  // zone (the next test never completes if it runs after this one).
  testWidgets(
    'first-launch check does not setState after dispose during settings box open',
    (tester) async {
      // Capture debugPrint: _handleFirstLaunch swallows the
      // dispose error in its own catch (logging it via the
      // Logger, which uses debugPrint), so takeException
      // alone cannot see the bug.
      final logged = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) {
          logged.add(message);
        }
      };
      try {
        // The real OnboardingService opens the settings box
        // itself (HiveOnboardingStorage), which would shrink
        // the box-open race window at main.dart:536 to a
        // microtask. The in-memory storage reports onboarding
        // as completed so no dialog is shown and the
        // first-launch check proceeds straight to the settings
        // box open. Delete the box (real I/O, so runAsync) to
        // restore the async race window.
        await tester.runAsync(
          () => Hive.deleteBoxFromDisk(HiveBoxNames.settings),
        );

        await tester.pumpWidget(
          buildMainScreenApp(
            // The real repository keeps the settings box open async, which is
            // the race window this test drives.
            settingsRepository: SettingsRepository(),
            onboardingService: OnboardingService(
              storage: InMemoryOnboardingStorage({
                OnboardingService.onboardingKey: true,
              }),
            ),
          ),
        );
        // The first frame's postframe callback runs
        // _handleFirstLaunch; it reaches
        // `await Hive.openBox(HiveBoxNames.settings)`, which
        // performs real async file I/O.
        await tester.pump();

        // Session exit (root route replaced) disposes
        // MainScreen while the settings box open is still in
        // flight.
        await tester.pumpWidget(const Placeholder());

        // Drive the in-flight box open to completion: in this
        // environment real I/O events only fire while the real
        // event loop runs (runAsync), and the async chain's
        // continuations only run when pump flushes microtasks.
        // Pre-fix, the chain then called setState on the
        // disposed State ("setState() called after dispose()").
        for (
          var i = 0;
          i < 100 && !Hive.isBoxOpen(HiveBoxNames.settings);
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        // Flush the chain's final continuation (the banner
        // setState).
        await tester.pump();

        expect(
          logged.where((m) => m.contains('setState() called after dispose')),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      } finally {
        debugPrint = originalDebugPrint;
      }
    },
  );

}
