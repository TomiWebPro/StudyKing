import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/hive_init_helper.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _settings;

  _FakeSettingsRepository({bool reduceMotion = false})
      : _settings = SettingsBox()..reduceMotion = reduceMotion;

  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(_settings);
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

class _FakeSettingsController extends SettingsController {
  _FakeSettingsController({bool reduceMotion = false})
      : super(_FakeSettingsRepository(reduceMotion: reduceMotion));
}

Widget _buildTestApp({
  NavigatorObserver? observer,
  OnboardingService? service,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => _FakeSettingsController(),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: observer != null ? [observer] : [],
      home: Scaffold(body: OnboardingDialog(service: service)),
      routes: {
        AppRoutes.dashboard: (_) => const Scaffold(
              body: Center(child: Text('Dashboard')),
            ),
        AppRoutes.subjectSelection: (_) => const Scaffold(
              body: Center(child: Text('Subject Selection Screen')),
            ),
        AppRoutes.quickGuide: (_) => const Scaffold(
              body: Center(child: Text('Quick Guide Screen')),
            ),
      },
    ),
  );
}

Future<void> pumpThroughAnimation(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> navigateToLastPage(WidgetTester tester) async {
  for (int i = 0; i < 5; i++) {
    await tester.tap(find.text('Next'));
    await pumpThroughAnimation(tester);
  }
}

/// Production nesting: the dialog is shown via [showDialog] over a
/// shell home route, mirroring main.dart's first-launch flow.
Future<void> pumpOnboardingDialogOverHome(
  WidgetTester tester, {
  required OnboardingService service,
  NavigatorObserver? observer,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => _FakeSettingsController(),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        navigatorObservers: observer != null ? [observer] : [],
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                const Text('Home'),
                ElevatedButton(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => OnboardingDialog(service: service),
                  ),
                  child: const Text('Show onboarding'),
                ),
              ],
            ),
          ),
        ),
        routes: {
          AppRoutes.dashboard: (_) => const Scaffold(
                body: Center(child: Text('Dashboard')),
              ),
        },
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('Show onboarding'));
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeHiveForIntegrationTests();
  });
  group('Onboarding → App flow', () {
    late OnboardingService service;

    setUp(() {
      service = OnboardingService(storage: InMemoryOnboardingStorage());
    });

    testWidgets('completing onboarding via Get Started persists completed flag',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(service: service));
      await tester.pump();

      expect(find.byType(OnboardingDialog), findsOneWidget);

      await navigateToLastPage(tester);
      await tester.tap(find.text('Get Started'));
      await tester.pump();
      await tester.pumpAndSettle();

      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });

    testWidgets(
        'skipping onboarding over the shell pops back, no Dashboard push',
        (tester) async {
      final observer = TestNavigatorObserver();
      await pumpOnboardingDialogOverHome(
        tester,
        service: service,
        observer: observer,
      );

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      // No dashboard route was pushed/replaced over the shell.
      expect(find.text('Dashboard'), findsNothing);
      expect(
        observer.navigatedRoutes
            .where((route) => route.settings.name == AppRoutes.dashboard),
        isEmpty,
      );
      expect(find.text('Home'), findsOneWidget);
      expect(find.byType(OnboardingDialog), findsNothing);
      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });

    testWidgets('completing onboarding over the shell persists and pops',
        (tester) async {
      await pumpOnboardingDialogOverHome(tester, service: service);

      await navigateToLastPage(tester);
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();

      expect(find.text('Dashboard'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(find.byType(OnboardingDialog), findsNothing);
      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });

    testWidgets('dont-show-again checkbox persists dontShowAgain flag via Add Subject',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(service: service));
      await tester.pump();

      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text("Don't show again"));
      await tester.pump();

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });

    testWidgets('dont-show-again checkbox with Get Started marks completed',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(service: service));
      await tester.pump();

      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text("Don't show again"));
      await tester.pump();

      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();

      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });
  });
}

class TestNavigatorObserver extends NavigatorObserver {
  final List<Route> navigatedRoutes = [];

  @override
  void didPush(Route route, Route? previousRoute) {
    navigatedRoutes.add(route);
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    if (newRoute != null) {
      navigatedRoutes.add(newRoute);
    }
  }
}
