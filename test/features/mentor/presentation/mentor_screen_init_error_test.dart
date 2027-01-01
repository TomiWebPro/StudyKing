import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider;
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/features/mentor/providers/mentor_providers.dart' show mentorEngagementNudgeRepoProvider, mentorSessionRepositoryProvider, mentorProgressTrackerProvider;
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'mentor_screen_test_helpers.dart';

class ThrowingStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() {
    throw Exception('RAW_EXCEPTION_SHOULD_NOT_APPEAR_HIVE_STACK');
  }
}

Widget _buildThrowingApp({bool localized = true, List<String>? navigatorRoutes}) {
  return ProviderScope(
    overrides: [
      studentIdServiceProvider.overrideWithValue(ThrowingStudentIdService()),
      llmServiceProvider.overrideWithValue(FakeLlmService()),
      settingsProvider.overrideWith(
        (ref) => SettingsController(FakeSettingsRepo()),
      ),
      plannerServiceProvider.overrideWithValue(FakePlannerService()),
      mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
      mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
      masteryGraphServiceProvider.overrideWithValue(FakeMasteryGraphService()),
      mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
    ],
    child: MaterialApp(
      localizationsDelegates: localized ? AppLocalizations.localizationsDelegates : null,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      onGenerateRoute: navigatorRoutes == null
          ? null
          : (settings) {
              if (settings.name != null) navigatorRoutes.add(settings.name!);
              return MaterialPageRoute(
                builder: (_) => const SizedBox.shrink(),
                settings: settings,
              );
            },
      home: const MentorScreen(),
    ),
  );
}

void main() {
  testWidgets('init failure is recoverable without app localizations', (tester) async {
    await tester.pumpWidget(_buildThrowingApp(localized: false));
    await tester.pumpAndSettle();
    expect(find.text('Could not start the mentor.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Go to Settings'), findsOneWidget);
  });

  group('MentorScreen init error generic message', () {
    testWidgets('catch path shows generic message and hides raw exception', (tester) async {
      await tester.pumpWidget(_buildThrowingApp());
      await tester.pumpAndSettle();

      // Generic l10n message should be visible
      expect(
        find.text('Could not start the mentor.'),
        findsOneWidget,
      );
      // Raw exception text must not leak to UI
      expect(find.textContaining('RAW_EXCEPTION_SHOULD_NOT_APPEAR'), findsNothing);
      expect(find.textContaining('Exception'), findsNothing);
    });

    testWidgets('generic error card still offers retry and settings actions', (tester) async {
      await tester.pumpWidget(_buildThrowingApp());
      await tester.pumpAndSettle();

      // From _buildInitErrorCard: goToSettings and retry buttons exist
      expect(find.text('Go to Settings'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('retry re-runs initialization and shows the error card again', (tester) async {
      await tester.pumpWidget(_buildThrowingApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Could not start the mentor.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('settings action navigates to api config', (tester) async {
      final navigatorRoutes = <String>[];
      await tester.pumpWidget(_buildThrowingApp(navigatorRoutes: navigatorRoutes));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Go to Settings'));
      await tester.pumpAndSettle();

      expect(navigatorRoutes, contains(AppRoutes.apiConfig));
    });
  });
}
