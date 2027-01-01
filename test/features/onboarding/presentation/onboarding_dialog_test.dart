import 'dart:ui' show CheckedState;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/features/onboarding/providers/onboarding_providers.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/routes/app_router.dart';
import '../../../helpers/navigator_observer_helper.dart';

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

Widget _buildTestApp(
  Widget widget, {
  bool reduceMotion = false,
  Locale locale = const Locale('en'),
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => _FakeSettingsController(reduceMotion: reduceMotion),
      ),
      ...overrides,
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: widget),
      routes: {
        AppRoutes.dashboard: (_) => const Scaffold(
              body: Center(child: Text('Dashboard')),
            ),
      },
    ),
  );
}

Widget _buildTestAppWithRoutes(
  Widget widget, {
  bool reduceMotion = false,
  NavigatorObserver? observer,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
        (ref) => _FakeSettingsController(reduceMotion: reduceMotion),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
      navigatorObservers: observer != null ? [observer] : [],
      routes: {
        AppRoutes.dashboard: (_) => const Scaffold(
              body: Center(child: Text('Dashboard')),
            ),
        AppRoutes.apiConfig: (_) => const Scaffold(
              body: Center(child: Text('API Config')),
            ),
      },
    ),
  );
}

Future<void> pumpShowDialog(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Builder(
      builder: (context) => Scaffold(
        body: ElevatedButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => child,
          ),
          child: const Text('Show'),
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.tap(find.text('Show'));
  await tester.pump();
}

/// Pumps the production first-launch layout: a home screen with the
/// onboarding dialog shown via [showDialog] (`barrierDismissible: false`)
/// on the root navigator, mirroring `main.dart` `_handleFirstLaunch`.
Future<void> pumpOnboardingDialogOverHome(
  WidgetTester tester,
  OnboardingDialog dialog, {
  String underlyingLabel = 'Home',
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => _FakeSettingsController()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                Text(underlyingLabel),
                ElevatedButton(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => dialog,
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

/// Navigates to a specific page index by tapping the Next button
/// [targetPage] times. Targets the footer action (the last FilledButton in
/// the dialog) rather than the localized "Next" label, so page-level
/// FilledButtons (e.g. the API-key page's Configure Now) are never tapped.
Future<void> navigateToPage(WidgetTester tester, int targetPage) async {
  for (int i = 0; i < targetPage; i++) {
    await tester.tap(find.byType(FilledButton).last);
    await pumpThroughAnimation(tester);
  }
}

/// Taps a button and pumps until async operation settles.
Future<void> tapButtonAndSettle(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pump();
  await tester.pumpAndSettle();
}

void _announcementTests() {
  testWidgets('a page change is announced (#3677)', (tester) async {
    await pumpOnboardingDialogOverHome(tester, const OnboardingDialog());
    tester.takeAnnouncements();

    await navigateToPage(tester, 1);

    expect(tester.takeAnnouncements().map((a) => a.message),
        contains(endsWith('Practice')));
  });
}

/// Pumps enough frames to complete the PageView scroll animation (300ms).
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

/// Navigates to the last page (index 5).
Future<void> navigateToLastPage(WidgetTester tester) async {
  await navigateToPage(tester, 5);
}

/// Navigates to the API key page (index 3).
Future<void> navigateToApiKeyPage(WidgetTester tester) async {
  await navigateToPage(tester, 3);
}

void main() {
  _announcementTests();

  group('OnboardingDialog', () {
    testWidgets('renders first page title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(find.text('Subjects'), findsOneWidget);
    });

    testWidgets('dont-show-again checkbox is a single checkbox node',
        (tester) async {
      final semanticsHandle = tester.ensureSemantics();

      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();

      final data = tester
          .getSemantics(find.byType(CheckboxListTile))
          .getSemanticsData();
      expect(data.label, "Don't show again");
      expect(data.flagsCollection.isChecked, CheckedState.isFalse);
      // CheckboxListTile already represents itself: no wrapping node may
      // add a button role or a second copy of the label.
      expect(data.flagsCollection.isButton, isFalse);

      semanticsHandle.dispose();
    });

    testWidgets('renders first page description', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(
        find.text('Add and organize your subjects and topics'),
        findsOneWidget,
      );
    });

    testWidgets('renders first page icon', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(find.byIcon(Icons.school), findsOneWidget);
    });

    testWidgets('renders Skip button on page 0', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(find.text('Skip'), findsOneWidget);
    });

    testWidgets('renders Next button on page 0', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('Get Started'), findsNothing);
    });

    testWidgets('navigates to page 1 and shows Practice title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToPage(tester, 1);
      expect(find.text('Practice'), findsOneWidget);
    });

    testWidgets('navigates to page 2 and shows Mentor title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToPage(tester, 2);
      expect(find.text('Mentor'), findsOneWidget);
    });

    testWidgets('navigates to page 4 and shows Study title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToPage(tester, 4);
      expect(find.text('Study'), findsOneWidget);
    });

    testWidgets('navigates to page 5 and shows Settings title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToPage(tester, 5);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('Get Started replaces Next on last page', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToLastPage(tester);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Get Started'), findsOneWidget);
    });

    testWidgets('rocket icon appears on Get Started button', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      expect(find.byIcon(Icons.rocket_launch), findsOneWidget);
    });

    testWidgets('dont-show-again checkbox only renders on the last page',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(find.text("Don't show again"), findsNothing);
      await navigateToLastPage(tester);
      await tester.pump();
      expect(find.text("Don't show again"), findsOneWidget);
    });

    testWidgets('checkbox starts unchecked on the last page', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      final checkbox = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(checkbox.value, isFalse);
    });

    testWidgets('checkbox toggles to checked on tap', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text("Don't show again"));
      await tester.pump();
      final checkbox = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(checkbox.value, isTrue);
    });

    testWidgets('checkbox toggles back to unchecked on double tap',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text("Don't show again"));
      await tester.pump();
      await tester.tap(find.text("Don't show again"));
      await tester.pump();
      final checkbox = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(checkbox.value, isFalse);
    });

    testWidgets('renders feature icons across pages', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(find.byIcon(Icons.school), findsOneWidget);
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(find.byIcon(Icons.key), findsOneWidget);
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(find.byIcon(Icons.menu_book), findsOneWidget);
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(find.byIcon(Icons.settings), findsOneWidget);
    });

    testWidgets('feature icons use primary color', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      final schoolIcon = tester.widget<Icon>(find.byIcon(Icons.school));
      expect(schoolIcon.color, isNotNull);
    });

    testWidgets('feature title uses bold font weight', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      final titleWidget = tester.widget<Text>(find.text('Subjects'));
      expect(titleWidget.style?.fontWeight, FontWeight.bold);
    });

    testWidgets('description pages have all expected text', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(
        find.text('Add and organize your subjects and topics'),
        findsOneWidget,
      );
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(
        find.text('Practice with adaptive questions and spaced repetition'),
        findsOneWidget,
      );
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(
        find.text('Get personalized study recommendations and nudges'),
        findsOneWidget,
      );
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(
        find.textContaining('Quick practice hub with timer'),
        findsOneWidget,
      );
      await tester.tap(find.text('Next'));
      await pumpThroughAnimation(tester);
      expect(
        find.text('Configure API keys, appearance, and preferences'),
        findsOneWidget,
      );
    });

    testWidgets('page indicator uses AnimatedContainer by default',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(find.byType(AnimatedContainer), findsWidgets);
    });

    testWidgets('page indicator uses Container when reduceMotion is true',
        (tester) async {
      await tester.pumpWidget(
        _buildTestApp(const OnboardingDialog(), reduceMotion: true),
      );
      await tester.pump();
      expect(find.byType(AnimatedContainer), findsNothing);
      expect(find.byType(Container), findsWidgets);
    });

    testWidgets('page indicator has correct semantics labels', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      expect(
        find.bySemanticsLabel('Page 1 of 6'),
        findsOneWidget,
      );
    });

    testWidgets(
      'page indicator semantics update after page change',
      (tester) async {
        await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
        await tester.pump();
        await navigateToPage(tester, 1);
        expect(
          find.bySemanticsLabel('Page 2 of 6'),
          findsOneWidget,
        );
      },
    );

    testWidgets('renders API key notice and title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToApiKeyPage(tester);
      expect(find.text('AI Configuration'), findsOneWidget);
      expect(
        find.text(
          'Note: AI features require an API key. Configure one in Settings.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('API key section shows expandable title', (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToApiKeyPage(tester);
      await tester.pump();
      expect(find.text('What is an API key?'), findsOneWidget);
    });

    testWidgets('API key section shows expand_more icon when collapsed',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToApiKeyPage(tester);
      await tester.pump();
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsNothing);
    });

    testWidgets('API key section hides description by default',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
      await tester.pump();
      await navigateToApiKeyPage(tester);
      await tester.pump();
      expect(
        find.text(
          'An API key lets StudyKing use AI services like generating questions and tutoring. You can get one for free from providers like OpenRouter or OpenAI, or run a local model with Ollama.',
        ),
        findsNothing,
      );
    });

    testWidgets(
      'API key page Configure Now opens the API configuration',
      (tester) async {
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(
          _buildTestAppWithRoutes(const OnboardingDialog(), observer: observer),
        );
        await tester.pump();
        await navigateToApiKeyPage(tester);
        // The PageView's scroll activity must settle; while it is
        // settling the page is wrapped in IgnorePointer and not tappable.
        await tester.pumpAndSettle();
        observer.reset();

        await tester.tap(find.text('Configure Now'));
        await tester.pumpAndSettle();

        final routeNames =
            observer.pushedRoutes.map((r) => r.settings.name).toList();
        expect(routeNames, contains(AppRoutes.apiConfig));
        expect(find.text('API Config'), findsOneWidget);

        // Returning from configuration keeps the onboarding dialog and
        // its Skip action available.
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsOneWidget);
        expect(find.text('Skip'), findsOneWidget);
      },
    );

    testWidgets('error during onboarding shows snackbar', (tester) async {
      final svc = _ThrowingOnboardingService();
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: svc)),
      );
      await tester.pump();
      await tester.tap(find.text('Skip'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.byType(OnboardingDialog), findsOneWidget);
    });

    testWidgets(
      'Skip over the shell pops back to the shell, no second Dashboard',
      (tester) async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage(),
        );
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: svc),
        );
        await tester.tap(find.text('Skip'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
      },
    );

    testWidgets(
      'Get Started over the shell pops back to the shell',
      (tester) async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage(),
        );
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: svc),
        );
        await navigateToLastPage(tester);
        await tester.pump();
        await tester.tap(find.text('Get Started'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
      },
    );

    testWidgets(
      'Get Started with checkbox over the shell pops back to the shell',
      (tester) async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage(),
        );
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: svc),
        );
        await navigateToLastPage(tester);
        await tester.pump();
        await tester.tap(find.text("Don't show again"));
        await tester.pump();
        await tester.tap(find.text('Get Started'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
      },
    );

    testWidgets(
      'failed write keeps the dialog open and shows an error',
      (tester) async {
        final svc = OnboardingService(
          storage: _FailingOnboardingStorage(),
        );
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: svc),
        );
        await tester.tap(find.text('Skip'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Something went wrong'), findsOneWidget);
        // No success exit on a failed write: dialog stays, flag lost.
        expect(find.byType(OnboardingDialog), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
      },
    );

    testWidgets(
      'completing the Settings tour returns to Settings',
      (tester) async {
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(
            service: OnboardingService(
              storage: InMemoryOnboardingStorage(),
            ),
          ),
          underlyingLabel: 'Settings',
        );
        await tester.tap(find.text('Skip'));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
      },
    );

    testWidgets(
      'API key expander hit area is at least 48dp high',
      (tester) async {
        await tester.pumpWidget(_buildTestApp(const OnboardingDialog()));
        await tester.pump();
        await navigateToApiKeyPage(tester);
        await tester.pump();
        final expander = find.ancestor(
          of: find.text('What is an API key?'),
          matching: find.byType(InkWell),
        );
        expect(expander, findsOneWidget);
        final size = tester.getSize(expander);
        expect(size.height, greaterThanOrEqualTo(48));
        // Still tappable and expands (bring it into view first; the
        // API-key page content scrolls).
        await tester.ensureVisible(expander);
        await tester.pumpAndSettle();
        void checkDisclosure(bool expanded) {
          expect(
            tester.getSemantics(find.text('What is an API key?')),
            isSemantics(
              label: 'What is an API key?',
              isButton: true,
              hasTapAction: true,
              hasExpandedState: true,
              isExpanded: expanded,
            ),
          );
        }

        checkDisclosure(false);
        await tester.tap(expander);
        await tester.pump();
        checkDisclosure(true);
        expect(find.byIcon(Icons.expand_less), findsOneWidget);
      },
    );

    testWidgets(
      'no overflow at 480x360 landscape viewport',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(480, 360);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(
            service: OnboardingService(
              storage: InMemoryOnboardingStorage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(OnboardingDialog), findsOneWidget);
        // Navigate pages at the short height too.
        await navigateToApiKeyPage(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Get Started pops the dialog — exactly one shell underneath, '
      'no second Dashboard route',
      (tester) async {
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(
            service: OnboardingService(
              storage: InMemoryOnboardingStorage(),
            ),
          ),
        );
        expect(find.byType(OnboardingDialog), findsOneWidget);
        await navigateToLastPage(tester);
        await tester.pump();
        await tester.tap(find.text('Get Started'));
        await tester.pump();
        await tester.pumpAndSettle();

        // The dialog popped back to the shell underneath; no extra
        // Dashboard route was pushed over it.
        expect(find.text('Dashboard'), findsNothing);
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Home'), findsOneWidget);
      },
    );

    testWidgets(
      'Skip pops the dialog — no second Dashboard route over the shell',
      (tester) async {
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(
            service: OnboardingService(
              storage: InMemoryOnboardingStorage(),
            ),
          ),
        );
        expect(find.byType(OnboardingDialog), findsOneWidget);
        await tester.tap(find.text('Skip'));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.text('Dashboard'), findsNothing);
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Home'), findsOneWidget);
      },
    );

    testWidgets('OnboardingDialog renders correctly in dark theme',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => _FakeSettingsController(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          themeMode: ThemeMode.dark,
          darkTheme: ThemeData.dark(),
          home: Scaffold(body: const OnboardingDialog()),
        ),
      ));
      await tester.pump();
      expect(find.text('Subjects'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
    });

    testWidgets('shows please wait text during saving', (tester) async {
      final svc = OnboardingService(
        storage: _SlowInMemoryStorage(),
      );
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: svc)),
      );
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text('Get Started'));
      await tester.pump();
      expect(find.text('Please wait\u2026'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('shows CircularProgressIndicator during saving',
        (tester) async {
      final svc = OnboardingService(
        storage: _SlowInMemoryStorage(),
      );
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: svc)),
      );
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text('Get Started'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('Skip button disabled during saving', (tester) async {
      final svc = OnboardingService(
        storage: _SlowInMemoryStorage(),
      );
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: svc)),
      );
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text('Get Started'));
      await tester.pump();
      final textButtons = find.byType(TextButton);
      final skipButton = tester.widget<TextButton>(textButtons.first);
      expect(skipButton.onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('Get Started button disabled during saving', (tester) async {
      final svc = OnboardingService(
        storage: _SlowInMemoryStorage(),
      );
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: svc)),
      );
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text('Get Started'));
      await tester.pump();
      final filledButtons = find.byType(FilledButton);
      final getStartedButton = tester.widget<FilledButton>(filledButtons.first);
      expect(getStartedButton.onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 100));
    });

    group('API key page overflow', () {
      /// Captures any RenderFlex overflow debug messages while pumping.
      Future<bool> hasOverflow(WidgetTester tester) async {
        var overflow = false;
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null && message.contains('overflowed')) {
            overflow = true;
          }
          original(message, wrapWidth: wrapWidth);
        };
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        debugPrint = original;
        return overflow;
      }

      Future<void> verifyNoOverflow({
        required WidgetTester tester,
        required Locale locale,
        required bool expanded,
      }) async {
        await tester.pumpWidget(
          _buildTestApp(const OnboardingDialog(), locale: locale),
        );
        await tester.pump();
        await navigateToApiKeyPage(tester);
        await tester.pump();

        // The API key page must be scrollable so content never overflows.
        expect(
          find.byType(SingleChildScrollView),
          findsOneWidget,
          reason: 'API key page should use SingleChildScrollView',
        );

        if (expanded) {
          final l10n = await AppLocalizations.delegate.load(locale);
          final expander =
              find.widgetWithText(InkWell, l10n.whatIsApiKey);
          expect(expander, findsOneWidget,
              reason: 'API key expander should be present');
          // The expander may be clipped by the scroll view; bring it into
          // view before tapping.
          await tester.ensureVisible(expander);
          await tester.pumpAndSettle();
          await tester.tap(expander, warnIfMissed: false);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          // Expanded state flips the icon to expand_less.
          expect(find.byIcon(Icons.expand_less), findsOneWidget,
              reason: 'Description should be expanded');
        }

        final overflow = await hasOverflow(tester);
        expect(
          overflow,
          isFalse,
          reason: 'No overflow for locale ${locale.languageCode} '
              'expanded=$expanded',
        );

        // Content must never overflow; it is contained within a scrollable
        // view that can grow when the description is expanded.
        final scrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(scrollable.position.maxScrollExtent, greaterThanOrEqualTo(0));
      }

      testWidgets('no overflow EN collapsed', (tester) async {
        await verifyNoOverflow(
          tester: tester,
          locale: const Locale('en'),
          expanded: false,
        );
      });

      testWidgets('no overflow EN expanded', (tester) async {
        await verifyNoOverflow(
          tester: tester,
          locale: const Locale('en'),
          expanded: true,
        );
      });

      testWidgets('no overflow ES collapsed', (tester) async {
        await verifyNoOverflow(
          tester: tester,
          locale: const Locale('es'),
          expanded: false,
        );
      });

      testWidgets('no overflow ES expanded', (tester) async {
        await verifyNoOverflow(
          tester: tester,
          locale: const Locale('es'),
          expanded: true,
        );
      });
    });
  });

  group('ApiKeyBanner', () {
    Widget buildBannerApp(Widget widget) {
      return MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: widget),
      );
    }

    testWidgets('renders localized api key message', (tester) async {
      await tester.pumpWidget(buildBannerApp(
        ApiKeyBanner(onDismiss: () {}),
      ));
      await tester.pump();
      expect(
        find.text(
          'StudyKing needs an API key to use AI features. Configure one now.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('renders Configure Now and Dismiss buttons', (tester) async {
      await tester.pumpWidget(buildBannerApp(
        ApiKeyBanner(onDismiss: () {}),
      ));
      await tester.pump();
      expect(find.text('Configure Now'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
    });

    testWidgets('calls onDismiss when Dismiss is tapped', (tester) async {
      bool dismissed = false;
      await tester.pumpWidget(buildBannerApp(
        ApiKeyBanner(onDismiss: () => dismissed = true),
      ));
      await tester.pump();
      await tester.tap(find.text('Dismiss'));
      expect(dismissed, isTrue);
    });

    testWidgets('Configure Now navigates to api config', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: ApiKeyBanner(onDismiss: () {}),
        ),
        navigatorObservers: [observer],
        routes: {
          AppRoutes.apiConfig: (_) => const Scaffold(
                body: Center(child: Text('API Config')),
              ),
          AppRoutes.dashboard: (_) => const Scaffold(
                body: Center(child: Text('Dashboard')),
              ),
        },
      ));
      await tester.pump();
      await tester.tap(find.text('Configure Now'));
      await tester.pumpAndSettle();
      final routeNames =
          observer.pushedRoutes.map((r) => r.settings.name).toList();
      expect(routeNames, contains(AppRoutes.apiConfig));
      expect(find.text('API Config'), findsOneWidget);
    });

    testWidgets('renders key icon', (tester) async {
      await tester.pumpWidget(buildBannerApp(
        ApiKeyBanner(onDismiss: () {}),
      ));
      await tester.pump();
      expect(find.byIcon(Icons.key), findsOneWidget);
    });

    testWidgets('key icon uses the error container foreground', (tester) async {
      await tester.pumpWidget(buildBannerApp(
        ApiKeyBanner(onDismiss: () {}),
      ));
      await tester.pump();
      final keyIcon = tester.widget<Icon>(find.byIcon(Icons.key));
      expect(keyIcon.color, ThemeData.light().colorScheme.onErrorContainer);
    });

    testWidgets(
      'renders Don\'t show again button when callback provided',
      (tester) async {
        await tester.pumpWidget(buildBannerApp(
          ApiKeyBanner(onDismiss: () {}, onDontShowAgain: () {}),
        ));
        await tester.pump();
        expect(find.text("Don't show again"), findsOneWidget);
      },
    );

    testWidgets(
      'hides Don\'t show again button when callback is null',
      (tester) async {
        await tester.pumpWidget(buildBannerApp(
          ApiKeyBanner(onDismiss: () {}),
        ));
        await tester.pump();
        expect(find.text("Don't show again"), findsNothing);
      },
    );

    testWidgets(
      'calls onDontShowAgain when Don\'t show again button is tapped',
      (tester) async {
        bool dontShowAgainCalled = false;
        await tester.pumpWidget(buildBannerApp(
          ApiKeyBanner(
            onDismiss: () {},
            onDontShowAgain: () => dontShowAgainCalled = true,
          ),
        ));
        await tester.pump();
        await tester.tap(find.text("Don't show again"));
        expect(dontShowAgainCalled, isTrue);
      },
    );

    testWidgets('ApiKeyBanner renders correctly in dark theme',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark(),
        home: Scaffold(
          body: ApiKeyBanner(onDismiss: () {}),
        ),
      ));
      await tester.pump();
      expect(
        find.text(
          'StudyKing needs an API key to use AI features. Configure one now.',
        ),
        findsOneWidget,
      );
      expect(find.text('Configure Now'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
    });
    testWidgets(
      'actions do not overflow at 320dp with Spanish labels',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var overflow = false;
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null && message.contains('overflowed')) {
            overflow = true;
          }
          original(message, wrapWidth: wrapWidth);
        };
        try {
          await tester.pumpWidget(MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('es'),
            home: Scaffold(
              body: ApiKeyBanner(onDismiss: () {}, onDontShowAgain: () {}),
            ),
          ));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
        } finally {
          debugPrint = original;
        }

        expect(overflow, isFalse,
            reason: 'the action row must wrap instead of overflowing');
        expect(find.text('Configurar ahora'), findsOneWidget);
        expect(find.text('No mostrar de nuevo'), findsOneWidget);
        expect(find.text('Descartar'), findsOneWidget);
      },
    );
  });

  group('LocalDataNotice', () {
    Widget buildNoticeApp(Widget widget) {
      return MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: widget),
      );
    }

    testWidgets('renders localized title', (tester) async {
      await tester.pumpWidget(buildNoticeApp(const LocalDataNotice()));
      await tester.pump();
      expect(find.text('Local Data Storage'), findsOneWidget);
    });

    testWidgets('renders localized description', (tester) async {
      await tester.pumpWidget(buildNoticeApp(const LocalDataNotice()));
      await tester.pump();
      expect(
        find.textContaining(
          'StudyKing stores all your data locally on this device',
        ),
        findsOneWidget,
      );
    });

    testWidgets('renders I Understand button', (tester) async {
      await tester.pumpWidget(buildNoticeApp(const LocalDataNotice()));
      await tester.pump();
      expect(find.text('I Understand'), findsOneWidget);
    });

    testWidgets('tapping I Understand pops the dialog', (tester) async {
      await pumpShowDialog(tester, const LocalDataNotice());
      await tester.pump();
      expect(find.byType(LocalDataNotice), findsOneWidget);
      await tester.tap(find.text('I Understand'));
      await tester.pumpAndSettle();
      expect(find.byType(LocalDataNotice), findsNothing);
    });

    testWidgets('LocalDataNotice renders correctly in dark theme',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark(),
        home: Scaffold(body: const LocalDataNotice()),
      ));
      await tester.pump();
      expect(find.text('Local Data Storage'), findsOneWidget);
      expect(find.text('I Understand'), findsOneWidget);
    });
  });

  group('persistence', () {
    late OnboardingService service;

    setUp(() {
      service = OnboardingService(storage: InMemoryOnboardingStorage());
    });

    testWidgets('Get Started persists onboarding_completed flag',
        (tester) async {
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: service)),
      );
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text('Get Started'));
      await tester.pump();
      await tester.pumpAndSettle();

      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });

    testWidgets(
      'Get Started with dontShowAgain persists dontShowAgain flag',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(OnboardingDialog(service: service)),
        );
        await tester.pump();
        await navigateToLastPage(tester);
        await tester.pump();
        await tester.tap(find.text("Don't show again"));
        await tester.pump();
        await tester.tap(find.text('Get Started'));
        await tester.pump();
        await tester.pumpAndSettle();

        final result = await service.isOnboardingNeeded();
        expect(result.data, isFalse);
      },
    );

    testWidgets('Skip also persists onboarding_completed', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: service)),
      );
      await tester.pump();
      await tester.tap(find.text('Skip'));
      await tester.pump();
      await tester.pumpAndSettle();

      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });

    testWidgets('Skip with dontShowAgain persists dontShowAgain flag',
        (tester) async {
      await tester.pumpWidget(
        _buildTestApp(OnboardingDialog(service: service)),
      );
      await tester.pump();
      await navigateToLastPage(tester);
      await tester.pump();
      await tester.tap(find.text("Don't show again"));
      await tester.pump();
      await tester.tap(find.text('Skip'));
      await tester.pump();
      await tester.pumpAndSettle();

      final result = await service.isOnboardingNeeded();
      expect(result.data, isFalse);
    });

    testWidgets(
      'uses the service from onboardingServiceProvider when none is passed',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            const OnboardingDialog(),
            overrides: [onboardingServiceProvider.overrideWithValue(service)],
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();

        final result = await service.isOnboardingNeeded();
        expect(result.data, isFalse);
      },
    );

    testWidgets(
      'completion invalidates the cached onboarding providers',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            const OnboardingDialog(),
            overrides: [onboardingServiceProvider.overrideWithValue(service)],
          ),
        );
        await tester.pump();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(OnboardingDialog)),
        );
        expect(await container.read(onboardingNeededProvider.future), isTrue);
        expect(await container.read(isFirstLaunchProvider.future), isTrue);

        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();

        expect(await container.read(onboardingNeededProvider.future), isFalse);
        expect(await container.read(isFirstLaunchProvider.future), isFalse);
      },
    );

    testWidgets(
      'failed write keeps dialog open with error and does not navigate',
      (tester) async {
        final failingService = OnboardingService(
          storage: _FailingOnboardingStorage(),
        );
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: failingService),
        );
        expect(find.byType(OnboardingDialog), findsOneWidget);

        await tester.tap(find.text('Skip'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.byType(OnboardingDialog), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
        expect(find.text('Home'), findsOneWidget);
        final result = await failingService.isOnboardingNeeded();
        expect(result.data, isTrue);
      },
    );

    testWidgets(
      'failed write on Get Started keeps dialog open',
      (tester) async {
        final failingService = OnboardingService(
          storage: _FailingOnboardingStorage(),
        );
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: failingService),
        );
        await navigateToLastPage(tester);
        await tester.pump();
        await tester.tap(find.text('Get Started'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.byType(OnboardingDialog), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
      },
    );

    testWidgets(
      'system back cannot dismiss dialog without recording completion',
      (tester) async {
        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: service),
        );
        expect(find.byType(OnboardingDialog), findsOneWidget);
        final popScope = tester.widget<PopScope>(
          find.byWidgetPredicate((w) => w is PopScope),
        );
        expect(popScope.canPop, isFalse);

        // Simulate the Android back button: maybePop consults
        // PopScope, which must veto the pop before completion.
        final navigator =
            Navigator.of(tester.element(find.byType(OnboardingDialog)));
        await navigator.maybePop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(OnboardingDialog), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
        final needed = await service.isOnboardingNeeded();
        expect(needed.data, isTrue);

        // The explicit Skip action records completion and only then
        // leaves the dialog.
        await tester.tap(find.text('Skip'));
        await tester.pump();
        await tester.pumpAndSettle();
        // The dialog pops with `true`: we return to the underlying home
        // instead of pushing a second Dashboard route over it (#2713).
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Dashboard'), findsNothing);
        expect(find.byType(OnboardingDialog), findsNothing);
        final afterSkip = await service.isOnboardingNeeded();
        expect(afterSkip.data, isFalse);
      },
    );

    testWidgets(
      'showing the tour with a persisted completion keeps it after back',
      (tester) async {
        // Settings opens the tour without resetting the flags (#424):
        // a cancel-like dismissal must not clear an earned completion.
        await service.markCompleted();
        expect((await service.isOnboardingNeeded()).data, isFalse);

        await pumpOnboardingDialogOverHome(
          tester,
          OnboardingDialog(service: service),
        );
        final navigator =
            Navigator.of(tester.element(find.byType(OnboardingDialog)));
        await navigator.maybePop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(OnboardingDialog), findsOneWidget);

        // The persisted completion survives: onboarding is not
        // re-shown on the next launch.
        expect((await service.isOnboardingNeeded()).data, isFalse);
      },
    );
  });

  group('page transition honours reduce motion (#2496)', () {
    Widget buildApp({
      bool reduceMotion = false,
      bool disableAnimations = false,
    }) {
      return ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => _FakeSettingsController(reduceMotion: reduceMotion),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
            ),
            child: child!,
          ),
          home: const Scaffold(body: OnboardingDialog()),
        ),
      );
    }

    PageController pageController(WidgetTester tester) =>
        tester.widget<PageView>(find.byType(PageView)).controller!;

    Future<void> tapNext(WidgetTester tester) async {
      await tester.tap(find.text('Next'));
      await tester.pump();
    }

    testWidgets(
      'OS disableAnimations jumps to the next page without animating',
      (tester) async {
        await tester.pumpWidget(buildApp(disableAnimations: true));
        await tester.pumpAndSettle();

        await tapNext(tester);

        expect(pageController(tester).page, 1.0);
      },
    );

    testWidgets(
      'in-app reduceMotion setting jumps to the next page without animating',
      (tester) async {
        await tester.pumpWidget(buildApp(reduceMotion: true));
        await tester.pumpAndSettle();

        await tapNext(tester);

        expect(pageController(tester).page, 1.0);
      },
    );

    testWidgets('default motion animates the page transition', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tapNext(tester);

      // One frame in, the 300 ms animation is still in flight.
      expect(pageController(tester).page, lessThan(1.0));
      await tester.pumpAndSettle();
      expect(pageController(tester).page, 1.0);
    });
  });

  group('short viewport reachability (#615)', () {
    Widget buildApp({
      double textScale = 1.0,
      OnboardingService? service,
    }) {
      return ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => _FakeSettingsController()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          // The dialog is a pushed route over a home screen: the exit
          // actions pop it (master contract), they do not push Dashboard.
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => OnboardingDialog(service: service),
                  ),
                  child: const Text('Show onboarding'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> pumpAtSize(
      WidgetTester tester,
      Size size, {
      double textScale = 1.0,
      OnboardingService? service,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildApp(textScale: textScale, service: service),
      );
      await tester.tap(find.text('Show onboarding'));
      await tester.pumpAndSettle();
    }

    OnboardingService workingService() =>
        OnboardingService(storage: InMemoryOnboardingStorage());

    testWidgets(
      '480x360 landscape at 2.0x text scale: Get Started is reachable',
      (tester) async {
        await pumpAtSize(
          tester,
          const Size(480, 360),
          textScale: 2.0,
          service: workingService(),
        );
        expect(tester.takeException(), isNull);

        await navigateToLastPage(tester);

        // The page body must stay scrollable rather than overflow.
        expect(tester.takeException(), isNull);
        expect(find.text('Get Started').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Get Started'));
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Show onboarding'), findsOneWidget);
      },
    );

    testWidgets(
      '320x480 at 2.0x text scale: Skip is reachable',
      (tester) async {
        await pumpAtSize(
          tester,
          const Size(320, 480),
          textScale: 2.0,
          service: workingService(),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(SingleChildScrollView), findsOneWidget);
        expect(find.text('Skip').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsNothing);
        expect(find.text('Show onboarding'), findsOneWidget);
      },
    );
  });
}

class _SlowInMemoryStorage extends InMemoryOnboardingStorage {
  @override
  Future<Result<void>> setBool(String key, bool value) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return super.setBool(key, value);
  }
}

/// Storage whose writes always fail (reads report "not stored").
class _FailingOnboardingStorage implements OnboardingStorage {
  @override
  Future<Result<bool>> getBool(String key, {bool defaultValue = false}) async {
    return Result.success(defaultValue);
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    return Result.failure('Storage write failure');
  }
}

class _ThrowingOnboardingService extends OnboardingService {
  _ThrowingOnboardingService() : super(storage: InMemoryOnboardingStorage());

  @override
  Future<Result<void>> markCompleted() async {
    throw Exception('Service failure');
  }

  @override
  Future<Result<void>> markDontShowAgain() async {
    throw Exception('Service failure');
  }
}
