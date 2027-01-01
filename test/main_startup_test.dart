import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_migration.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show engagementSchedulerProvider, localeProvider, selectedModelProvider;
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/core/providers/llm_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show settingsProvider, SettingsController;
import 'package:studyking/core/widgets/splash_screen.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/main.dart' as app;

/// Settings repository stub: the startup tests only need the controller to
/// exist without Hive; the preloaded-settings callback replaces its state.
class _FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async =>
      Result.success(SettingsBox());
}

/// Settings as they were stored by an earlier launch.
class _StoredSettings extends SettingsController {
  _StoredSettings() : super(_FakeSettingsRepository()) {
    state = SettingsBox(selectedModel: 'stored-model');
  }
}

/// Notes which model the providers hold when it is started.
class _RecordingScheduler extends Fake implements EngagementScheduler {
  _RecordingScheduler(this._model);

  final String Function() _model;
  String? modelAtInit;

  @override
  Future<Result<void>> init() async {
    modelAtInit = _model();
    return Result.success(null);
  }

  @override
  Future<Result<void>> updateSettings(SettingsBox settings) async =>
      Result.success(null);

  @override
  Future<Result<void>> updateMentorService(MentorService? mentor) async =>
      Result.success(null);

  @override
  Future<Result<void>> startProactiveTriggerChecks({Duration? interval}) async =>
      Result.success(null);

  @override
  Future<Result<void>> runDailyCheckCatchUpIfDue() async =>
      Result.success(null);

  @override
  void dispose() {}
}

Widget _buildApp({
  required Locale locale,
  required app.StartupInitializer initializer,
  Duration startupTimeout = const Duration(seconds: 30),
  Future<void> Function()? storageResetter,
  Future<Result<void>> Function()? preRunAppInitializer,
  bool preRunAppFailed = false,
}) {
  return ProviderScope(
    overrides: [
      localeProvider.overrideWith((ref) => locale),
    ],
    child: app.StudyKingApp(
      startupInitializer: initializer,
      startupTimeout: startupTimeout,
      storageResetter: storageResetter,
      preRunAppInitializer: preRunAppInitializer,
      preRunAppFailed: preRunAppFailed,
    ),
  );
}

void main() {
  group('StudyKingApp startup (#2268)', () {
    testWidgets('failing startup reaches the error state, not the splash',
        (tester) async {
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: ({onSettingsLoaded}) async =>
              Result<void>.failure('database init failed'),
        ),
      );
      // First frame: splash. Post-frame callback launches startup.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });

    testWidgets('failure detail is shown on the error screen', (tester) async {
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: ({onSettingsLoaded}) async => Result<void>.failure(
            'Your encrypted study data cannot be opened.',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(
        find.text('Your encrypted study data cannot be opened.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('retry after a failure re-runs startup', (tester) async {
      var calls = 0;
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          startupTimeout: const Duration(milliseconds: 50),
          initializer: ({onSettingsLoaded}) {
            calls++;
            if (calls == 1) {
              return Future.value(Result<void>.failure('first failure'));
            }
            return never.future;
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);

      await tester.tap(find.text('Retry'));
      await tester.pump();

      // Retry returns to the splash and launches a second run instead of
      // staying on the error screen.
      expect(find.byType(app.StartupErrorScreen), findsNothing);
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(calls, 2);

      // Let the second run time out so its timer is not left pending.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);

      never.complete(Result<void>.success(null));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('throwing startup reaches the error state', (tester) async {      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: ({onSettingsLoaded}) async => throw StateError('hive exploded'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });

    testWidgets('timing-out startup reaches the error state',
        (tester) async {
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: ({onSettingsLoaded}) => never.future,
          startupTimeout: const Duration(milliseconds: 50),
        ),
      );
      await tester.pump();
      expect(find.byType(SplashScreen), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a newer database version blocks startup with a downgrade screen',
        (tester) async {
      const downgrade = UnsupportedDatabaseVersionException(
        storedVersion: 3,
        supportedVersion: 2,
      );
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: ({onSettingsLoaded}) async => Result<void>.failure(downgrade.message),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.textContaining('Downgrading is not supported'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // The normal app shell must not render over the uninitialized database.
      expect(app.startupState, app.AppStartupState.failed);
      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(tester.takeException(), isNull);
    });
  });

  group('startup retry (#3841)', () {
    testWidgets(
        'Retry repeats a failed pre-runApp setup and only relaunches after it '
        'succeeds', (tester) async {
      var preRunCalls = 0;
      var startupCalls = 0;
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          preRunAppFailed: true,
          preRunAppInitializer: () async {
            preRunCalls++;
            if (preRunCalls == 1) return Result<void>.failure('guards failed');
            return Result<void>.success(null);
          },
          initializer: ({onSettingsLoaded}) async {
            startupCalls++;
            return Result<void>.failure('still broken');
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The pre-runApp setup failed: startup is never launched on its own.
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(startupCalls, 0);

      // First Retry: the repeated setup fails again -> no launch, no bypass.
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(preRunCalls, 1);
      expect(startupCalls, 0);
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);

      // Second Retry: the setup succeeds -> startup runs once.
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(preRunCalls, 2);
      expect(startupCalls, 1);
      expect(find.text('still broken'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a late result from the timed-out attempt does not override the '
        'retried run', (tester) async {
      final first = Completer<Result<void>>();
      var startupCalls = 0;
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          startupTimeout: const Duration(milliseconds: 50),
          initializer: ({onSettingsLoaded}) {
            startupCalls++;
            if (startupCalls == 1) return first.future;
            return Future.value(Result<void>.failure('second failed'));
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(startupCalls, 2);
      expect(find.text('second failed'), findsOneWidget);

      // The abandoned first attempt finally succeeds: it belongs to an old
      // generation, so the app must not flip to ready behind the error.
      first.complete(Result<void>.success(null));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(app.startupState, isNot(app.AppStartupState.ready));
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.text('second failed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Retry after a normal startup failure skips the pre-run setup',
        (tester) async {
      var preRunCalls = 0;
      var startupCalls = 0;
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          preRunAppInitializer: () async {
            preRunCalls++;
            return Result<void>.success(null);
          },
          initializer: ({onSettingsLoaded}) async {
            startupCalls++;
            return Result<void>.failure('database init failed');
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The pre-runApp setup already succeeded for this launch: no repeat.
      expect(preRunCalls, 0);
      expect(startupCalls, 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('LLM core services startup gate (#1156)', () {
    testWidgets('shell does not flip ready until the LLM services settle',
        (tester) async {
      final llmReady = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localeProvider.overrideWith((ref) => const Locale('en')),
            llmCoreServicesReadyProvider
                .overrideWith((ref) => llmReady.future),
          ],
          child: app.StudyKingApp(
            startupInitializer: ({onSettingsLoaded}) async => Result<void>.success(null),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Database startup succeeded, but the box-backed LLM init has not:
      // the shell must stay behind the splash.
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(app.startupState, app.AppStartupState.initializing);

      llmReady.completeError(
        StateError('LLM core services failed to initialize: LlmTaskManager'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.textContaining('LlmTaskManager'), findsOneWidget);
      expect(app.startupState, app.AppStartupState.failed);
      expect(tester.takeException(), isNull);
    });

    testWidgets('retry invalidates a failed LLM readiness so it runs again',
        (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localeProvider.overrideWith((ref) => const Locale('en')),
            llmCoreServicesReadyProvider.overrideWith((ref) {
              attempts++;
              return Future<void>.error(StateError(
                'LLM core services failed to initialize: attempt $attempts',
              ));
            }),
          ],
          child: app.StudyKingApp(
            startupInitializer: ({onSettingsLoaded}) async => Result<void>.success(null),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('attempt 1'), findsOneWidget);
      expect(attempts, 1);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Behavioural assertion: retry invalidated the ready provider, so it
      // ran again instead of replaying the cached error.
      expect(attempts, 2);
      expect(find.textContaining('attempt 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('startup splash theming (#440)', () {
    testWidgets(
        'platform dark mode renders the app dark theme, not the default M3 palette',
        (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: ({onSettingsLoaded}) => never.future,
        ),
      );
      await tester.pump();

      final theme = Theme.of(tester.element(find.byType(SplashScreen)));
      expect(theme.brightness, Brightness.dark);
      // The app's dark primary, not Flutter's default M3 purple.
      expect(theme.colorScheme.primary, const Color(0xFF79DFCB));
      expect(theme.colorScheme.primary, isNot(const Color(0xFF6750A4)));

      never.complete(Result<void>.failure('test finished'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('platform light mode renders the app light theme',
        (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: ({onSettingsLoaded}) => never.future,
        ),
      );
      await tester.pump();

      final theme = Theme.of(tester.element(find.byType(SplashScreen)));
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, const Color(0xFF00665D));
      expect(theme.colorScheme.primary, isNot(const Color(0xFF6750A4)));

      never.complete(Result<void>.failure('test finished'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });
  });

  group('splash localization (#2273)', () {
    testWidgets('splash renders in Spanish under a Spanish locale',
        (tester) async {
      final never = Completer<Result<void>>();
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('es'),
          initializer: ({onSettingsLoaded}) => never.future,
        ),
      );
      await tester.pump();

      expect(find.byType(SplashScreen), findsOneWidget);
      // Localized tagline and loading text, never the English fallbacks.
      expect(
        find.text('Compañero de aprendizaje con IA'),
        findsOneWidget,
      );
      expect(find.text('Cargando...'), findsOneWidget);
      expect(find.text('AI-Native Learning Companion'), findsNothing);
      expect(find.text('Loading...'), findsNothing);
      expect(tester.takeException(), isNull);

      // Release the pending startup so its timeout timer is cancelled
      // instead of leaking past the end of the test.
      never.complete(Result<void>.failure('test finished'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });
  });

  group('pre-runApp failure retry (#1435)', () {
    Widget buildApp({
      required Future<Result<void>> Function() preRunAppInitializer,
      required app.StartupInitializer startupInitializer,
    }) {
      return ProviderScope(
        overrides: [
          localeProvider.overrideWith((ref) => const Locale('en')),
        ],
        child: app.StudyKingApp(
          preRunAppFailed: true,
          preRunAppInitializer: preRunAppInitializer,
          startupInitializer: startupInitializer,
        ),
      );
    }

    testWidgets(
        'a pre-runApp failure renders the error/retry UI without launching '
        'startup', (tester) async {
      var startupCalls = 0;
      await tester.pumpWidget(
        buildApp(
          preRunAppInitializer: () async => Result<void>.success(null),
          startupInitializer: ({onSettingsLoaded}) async {
            startupCalls++;
            return Result<void>.success(null);
          },
        ),
      );
      await tester.pump();

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // Storage is not initialized: startup must not run against it.
      expect(startupCalls, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('retry re-attempts the pre-runApp setup, then launches startup',
        (tester) async {
      var preRunAppCalls = 0;
      final pendingStartup = Completer<Result<void>>();
      await tester.pumpWidget(
        buildApp(
          preRunAppInitializer: () async {
            preRunAppCalls++;
            return Result<void>.success(null);
          },
          startupInitializer: ({onSettingsLoaded}) => pendingStartup.future,
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(preRunAppCalls, 1);
      // The successful re-attempt relaunched startup: splash while pending.
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byType(app.StartupErrorScreen), findsNothing);

      // Release the pending startup so its timeout timer is cancelled.
      pendingStartup.complete(Result<void>.failure('test finished'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('a failed retry keeps the error screen with the new detail',
        (tester) async {
      var preRunAppCalls = 0;
      await tester.pumpWidget(
        buildApp(
          preRunAppInitializer: () async {
            preRunAppCalls++;
            return Result<void>.failure('hive still broken');
          },
          startupInitializer: ({onSettingsLoaded}) async => Result<void>.success(null),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(preRunAppCalls, 1);
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.text('hive still broken'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('provider seeding (#1436)', () {
    testWidgets('the AI setup is in place before the scheduler starts (#4135)',
        (tester) async {
      late _RecordingScheduler scheduler;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localeProvider.overrideWith((ref) => const Locale('en')),
            llmCoreServicesReadyProvider.overrideWith((ref) async {}),
            settingsProvider.overrideWith((ref) => _StoredSettings()),
            engagementSchedulerProvider.overrideWith(
              (ref) => scheduler = _RecordingScheduler(
                () => ref.read(selectedModelProvider),
              ),
            ),
          ],
          child: app.StudyKingApp(
            startupInitializer: ({onSettingsLoaded}) async =>
                Result<void>.success(null),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // init() runs the day's first check, the mentor check-in included.
      expect(scheduler.modelAtInit, 'stored-model');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'startup completing after the app is disposed does not write '
        'providers', (tester) async {
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final pendingStartup = Completer<Result<void>>();
        await tester.pumpWidget(
          _buildApp(
            locale: const Locale('en'),
            initializer: ({onSettingsLoaded}) => pendingStartup.future,
          ),
        );
        await tester.pump(); // Splash frame; the startup was launched.

        // Session exit (root replaced) disposes the app state while
        // startup is still in flight.
        await tester.pumpWidget(const Placeholder());
        pendingStartup.complete(Result<void>.success(null));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tester.takeException(), isNull);
        expect(
          logs.where((l) => l.contains('Failed to seed AI configuration')),
          isEmpty,
          reason: 'a disposed state must not attempt provider writes',
        );
      } finally {
        debugPrint = originalDebugPrint;
      }
    });
  });

  group('startup key-loss recovery (#3403)', () {
    Future<void> pumpStartup(
      WidgetTester tester, {
      required app.StartupInitializer initializer,
      Future<void> Function()? storageResetter,
    }) async {
      await tester.pumpWidget(
        _buildApp(
          locale: const Locale('en'),
          initializer: initializer,
          storageResetter: storageResetter,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('a missing key offers the reset action next to Retry',
        (tester) async {
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async =>
            throw const HiveKeyUnavailableException.missingKey(),
      );

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Reset local data'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a corrupt stored key (keyMismatch) offers the reset action',
        (tester) async {
      // #3981: a mangled or wrong-length stored key is classified as
      // keyMismatch, so the startup screen must offer the confirmed reset
      // instead of a retry that can never succeed.
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async => throw HiveKeyUnavailableException.keyMismatch(
          ArgumentError('invalid data key length'),
        ),
      );

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Reset local data'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unreadable and unwritable keys stay retry-only',
        (tester) async {
      for (final failure in <Object>[
        HiveKeyUnavailableException.unreadable(
          StateError('keystore temporarily locked'),
        ),
        const HiveKeyUnavailableException.unwritable(),
      ]) {
        await pumpStartup(
          tester,
          initializer: ({onSettingsLoaded}) async => throw failure,
        );

        expect(find.byType(app.StartupErrorScreen), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Reset local data'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('a later transient failure hides the reset again',
        (tester) async {
      var startupCalls = 0;
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async {
          startupCalls++;
          if (startupCalls == 1) {
            throw const HiveKeyUnavailableException.missingKey();
          }
          throw HiveKeyUnavailableException.unreadable(
            StateError('keystore temporarily locked'),
          );
        },
      );

      expect(find.text('Reset local data'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The kind is per attempt: the old permanent failure must not keep
      // the destructive action on screen.
      expect(find.text('Reset local data'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a non-key startup failure stays retry-only', (tester) async {
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async =>
            Result<void>.failure('database init failed'),
      );

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Reset local data'), findsNothing);
    });

    testWidgets('Retry never calls the storage resetter', (tester) async {
      var resetCalls = 0;
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async =>
            throw const HiveKeyUnavailableException.missingKey(),
        storageResetter: () async => resetCalls++,
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(resetCalls, 0);
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
    });

    testWidgets(
        'the reset needs the exact typed phrase, runs once, then re-runs '
        'startup', (tester) async {
      var startupCalls = 0;
      var resetCalls = 0;
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async {
          startupCalls++;
          if (startupCalls == 1) {
            throw const HiveKeyUnavailableException.missingKey();
          }
          // Keep the second attempt on the error screen so this test does
          // not need the whole provider-initialized shell.
          return Result<void>.failure('still broken');
        },
        storageResetter: () async {
          resetCalls++;
        },
      );

      await tester.tap(find.text('Reset local data'));
      await tester.pumpAndSettle();

      Finder confirmButton() => find.widgetWithText(FilledButton, 'Reset local data');
      expect(tester.widget<FilledButton>(confirmButton()).onPressed, isNull);

      // Near misses never enable the destructive action.
      await tester.enterText(find.byType(TextField), 'reset');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirmButton()).onPressed, isNull);

      await tester.enterText(find.byType(TextField), 'RESET');
      await tester.pump();
      expect(
        tester.widget<FilledButton>(confirmButton()).onPressed,
        isNotNull,
      );

      await tester.tap(confirmButton());
      await tester.pumpAndSettle();

      expect(resetCalls, 1);
      expect(startupCalls, 2);
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(find.text('still broken'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed reset shows the error and does not retry',
        (tester) async {
      var startupCalls = 0;
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async {
          startupCalls++;
          throw const HiveKeyUnavailableException.manifestMissing();
        },
        storageResetter: () async =>
            throw StateError('secure storage unavailable'),
      );

      await tester.tap(find.text('Reset local data'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'RESET');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset local data'));
      await tester.pumpAndSettle();

      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(
        find.text(
          'Could not reset local data. Try again or restart the app.',
        ),
        findsOneWidget,
      );
      expect(startupCalls, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an in-flight reset disables a second one', (tester) async {
      final pending = Completer<void>();
      var resetCalls = 0;
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async =>
            throw const HiveKeyUnavailableException.missingKey(),
        storageResetter: () {
          resetCalls++;
          return pending.future;
        },
      );

      await tester.tap(find.text('Reset local data'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'RESET');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset local data'));
      await tester.pump();

      expect(resetCalls, 1);
      // Both startup actions are disabled while the reset is pending.
      expect(
        tester
            .widget<TextButton>(
              find.ancestor(
                of: find.text('Reset local data'),
                matching: find.bySubtype<TextButton>(),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Retry'),
                matching: find.bySubtype<FilledButton>(),
              ),
            )
            .onPressed,
        isNull,
      );

      pending.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(resetCalls, 1);
    });

    testWidgets(
        'a timed-out reset keeps both actions disabled until it settles',
        (tester) async {
      var startupCalls = 0;
      final pending = Completer<void>();
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async {
          startupCalls++;
          throw const HiveKeyUnavailableException.missingKey();
        },
        storageResetter: () => pending.future,
      );

      await tester.tap(find.text('Reset local data'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'RESET');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset local data'));
      await tester.pump();
      // Let the dialog finish closing; the reset spinner never settles, so
      // no pumpAndSettle while the reset is in flight.
      await tester.pump(const Duration(milliseconds: 300));

      // The bounded wait times out while the reset itself keeps running.
      await tester.pump(app.kStartupTimeout);
      await tester.pump();

      Finder retryButton() => find.ancestor(
            of: find.text('Retry'),
            matching: find.bySubtype<FilledButton>(),
          );
      Finder resetButton() => find.ancestor(
            of: find.text('Reset local data'),
            matching: find.bySubtype<TextButton>(),
          );
      // Retry must not reopen boxes the late reset would tear down (#3975).
      expect(tester.widget<FilledButton>(retryButton()).onPressed, isNull);
      expect(tester.widget<TextButton>(resetButton()).onPressed, isNull);
      expect(startupCalls, 1);

      // Only once the abandoned reset settles may startup retry.
      pending.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(startupCalls, 2);
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a timed-out reset that later fails re-enables the actions',
        (tester) async {
      var startupCalls = 0;
      final pending = Completer<void>();
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async {
          startupCalls++;
          throw const HiveKeyUnavailableException.missingKey();
        },
        storageResetter: () => pending.future,
      );

      await tester.tap(find.text('Reset local data'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'RESET');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset local data'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(app.kStartupTimeout);
      await tester.pump();

      // Still disabled while the abandoned reset runs (#3975).
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Retry'),
                matching: find.bySubtype<FilledButton>(),
              ),
            )
            .onPressed,
        isNull,
      );

      pending.completeError(StateError('late reset failure'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('Could not reset local data. Try again or restart the app.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Retry'),
                matching: find.bySubtype<FilledButton>(),
              ),
            )
            .onPressed,
        isNotNull,
      );
      // The late failure settles the reset; it never retries by itself.
      expect(startupCalls, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a synchronous reset failure shows the error',
        (tester) async {
      var startupCalls = 0;
      await pumpStartup(
        tester,
        initializer: ({onSettingsLoaded}) async {
          startupCalls++;
          throw const HiveKeyUnavailableException.missingKey();
        },
        storageResetter: () => throw StateError('resetter exploded'),
      );

      await tester.tap(find.text('Reset local data'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'RESET');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset local data'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('Could not reset local data. Try again or restart the app.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Retry'),
                matching: find.bySubtype<FilledButton>(),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(startupCalls, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('startup retry supersedes the previous run (#3384)', () {
    testWidgets(
        'a late settings callback from the timed-out run is ignored after '
        'Retry', (tester) async {
      final firstRun = Completer<void>();
      final secondRun = Completer<void>();
      var startupCalls = 0;

      SettingsBox settingsWithTheme(int themeMode) =>
          SettingsBox()..themeMode = themeMode;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localeProvider.overrideWith((ref) => const Locale('en')),
            settingsProvider.overrideWith(
              (ref) => SettingsController(_FakeSettingsRepository()),
            ),
          ],
          child: app.StudyKingApp(
            startupTimeout: const Duration(milliseconds: 50),
            startupInitializer: ({onSettingsLoaded}) async {
              startupCalls++;
              if (startupCalls == 1) {
                // Stuck past the timeout; finishes only after the retry.
                await firstRun.future;
                onSettingsLoaded?.call(settingsWithTheme(1));
                return Result<void>.success(null);
              }
              // The retried run applies fresh settings, then stays pending so
              // the shell (and its whole provider graph) never builds here.
              onSettingsLoaded?.call(settingsWithTheme(2));
              await secondRun.future;
              return Result<void>.failure('test finished');
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(app.StudyKingApp)),
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(container.read(settingsProvider).themeMode, 2);
      expect(app.startupState, app.AppStartupState.initializing);

      // The superseded run finishes late and reports stale settings: they
      // must neither overwrite the fresh run's state nor complete the app.
      // Zero-duration pumps flush its microtasks without advancing the
      // retried run's own startup timeout.
      firstRun.complete();
      await tester.pump();
      await tester.pump();
      expect(container.read(settingsProvider).themeMode, 2);
      expect(app.startupState, app.AppStartupState.initializing);

      // Let the retried run finish so no timer or future leaks past the test.
      secondRun.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(app.StartupErrorScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
