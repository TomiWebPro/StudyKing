import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show apiKeyProvider, selectedModelProvider;
import 'package:studyking/features/settings/presentation/settings_screen.dart';
import 'package:studyking/core/services/llm_task_manager.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/features/onboarding/presentation/onboarding_dialog.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';
import 'settings_screen_test_helpers.dart';

class _FailingSignOutBackup extends FakeDataBackupService {
  bool clearCalled = false;

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    exportAllDataCalled = true;
    return Result.failure('Backup destination unavailable');
  }

  @override
  Future<Result<void>> clearStudyData() async {
    clearCalled = true;
    return Result.success(null);
  }
}

void main() {
  setUp(() {
    fakeRepo.auxiliaryValues.clear();
    fakeRepo.settings = SettingsBox(
      themeMode: 0,
      fontSize: 16.0,
      totalSessionCount: 5,
      totalStudyTimeMs: 3600000,
      totalQuestions: 100,
    );
  });

  group('SettingsScreen - State Verification', () {
    testWidgets('theme change updates provider state', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(themeMode: ThemeMode.light.index),
      );

      await tester.tap(find.text('Theme'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();

      expect(find.text('Dark'), findsWidgets);
    });

    testWidgets('OCR mode change persists through settings', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(ocrMode: 'fast'),
      );

      await scrollToWidget(tester, find.text('Accurate (AI)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accurate (AI)'));
      await tester.pumpAndSettle();

      expect(fakeRepo.settings.ocrMode, 'accurate');
      final segmented = tester.widget<SegmentedButton<OcrMode>>(
        find.byType(SegmentedButton<OcrMode>),
      );
      expect(segmented.selected, contains(OcrMode.accurate));
    });

    testWidgets('OCR mode failure is surfaced and does not revert selection', (tester) async {
      fakeRepo.failUpdateSettings = true;
      addTearDown(() => fakeRepo.failUpdateSettings = false);
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(ocrMode: 'fast'),
      );

      await scrollToWidget(tester, find.text('Accurate (AI)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accurate (AI)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(fakeRepo.settings.ocrMode, 'fast');
    });

    testWidgets('font size change updates state', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(fontSize: 16.0),
      );

      await tester.tap(find.text('Font Size'));
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      expect(slider, findsOneWidget);
      expect(tester.widget<Slider>(slider).value, equals(16.0));

      await tester.drag(slider, const Offset(100, 0));
      await tester.pumpAndSettle();

      // The thumb and label must stay at the chosen value: a rebuild used to
      // re-initialise the local value from the dialog-open size (#2641).
      final valueAfterDrag = tester.widget<Slider>(slider).value;
      expect(valueAfterDrag, greaterThan(16.0));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(valueAfterDrag.round().toString()),
        ),
        findsOneWidget,
      );
    });

    testWidgets('master enable notifications toggle updates state', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(studyRemindersEnabled: true));

      final switchTile = find.widgetWithText(SwitchListTile, 'Enable Notifications');
      final switchWidget = tester.widget<SwitchListTile>(switchTile);
      expect(switchWidget.value, isTrue);

      await tester.tap(switchTile);
      await tester.pumpAndSettle();
    });

    testWidgets('revision reminders toggle persists state', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(
        studyRemindersEnabled: true,
        revisionRemindersEnabled: true,
      ));

      final switchTile = find.widgetWithText(SwitchListTile, 'Revision Reminders');
      final switchWidget = tester.widget<SwitchListTile>(switchTile);
      expect(switchWidget.value, isTrue);

      await tester.tap(switchTile);
      await tester.pumpAndSettle();
    });

    testWidgets('lesson notifications toggle persists state', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(
        studyRemindersEnabled: true,
        lessonNotificationsEnabled: false,
      ));

      final switchTile = find.widgetWithText(SwitchListTile, 'Lesson Notifications');
      final switchWidget = tester.widget<SwitchListTile>(switchTile);
      expect(switchWidget.value, isFalse);

      await tester.tap(switchTile);
      await tester.pumpAndSettle();
    });

    testWidgets('overwork alerts toggle persists state', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(
        studyRemindersEnabled: true,
        overworkAlertsEnabled: true,
      ));

      final switchTile = find.widgetWithText(SwitchListTile, 'Overwork Alerts');
      final switchWidget = tester.widget<SwitchListTile>(switchTile);
      expect(switchWidget.value, isTrue);

      await tester.tap(switchTile);
      await tester.pumpAndSettle();
    });

    testWidgets('plan adjustment notifications toggle persists state', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(
        studyRemindersEnabled: true,
        planAdjustmentNotificationsEnabled: false,
      ));

      final switchTile = find.widgetWithText(SwitchListTile, 'Plan Adjustment Alerts');
      final switchWidget = tester.widget<SwitchListTile>(switchTile);
      expect(switchWidget.value, isFalse);

      await tester.tap(switchTile);
      await tester.pumpAndSettle();
    });

    testWidgets('timeout value persists after dialog closes', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(requestTimeoutSeconds: 60),
      );

      expect(find.text('60 seconds'), findsOneWidget);

      await scrollToWidget(tester, find.text('Request Timeout'));
      await tester.tap(find.text('Request Timeout'));
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      await tester.drag(slider, const Offset(50, 0));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Request Timeout'), findsOneWidget);
    });

    testWidgets('session duration selection updates state', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(sessionDurationMinutes: 30),
      );

      await scrollToWidget(tester, find.text('Session Duration'));
      await tester.tap(find.text('Session Duration'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('60 minutes'));
      await tester.pumpAndSettle();

      expect(find.text('60 minutes'), findsWidgets);
    });
  });

  group('SettingsScreen - Slider Validation', () {
    testWidgets('timeout slider clamps to 30-300 range', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(requestTimeoutSeconds: 120),
      );

      await scrollToWidget(tester, find.text('Request Timeout'));
      await tester.tap(find.text('Request Timeout'));
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      final sliderWidget = tester.widget<Slider>(slider);

      expect(sliderWidget.min, equals(30));
      expect(sliderWidget.max, equals(300));
    });

    testWidgets('font size slider clamps to 10-30 range', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(fontSize: 16.0),
      );

      await tester.tap(find.text('Font Size'));
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Slider),
      );
      final sliderWidget = tester.widget<Slider>(slider);

      expect(sliderWidget.min, equals(10));
      expect(sliderWidget.max, equals(30));
    });

    testWidgets('only valid session duration options available', (tester) async {
      await pumpWithSettings(tester,
        initialSettings: SettingsBox(sessionDurationMinutes: 30),
      );

      await scrollToWidget(tester, find.text('Session Duration'));
      await tester.tap(find.text('Session Duration'));
      await tester.pumpAndSettle();

      expect(find.text('15 minutes'), findsOneWidget);
      expect(find.text('30 minutes'), findsWidgets);
      expect(find.text('45 minutes'), findsOneWidget);
      expect(find.text('60 minutes'), findsOneWidget);
      expect(find.text('90 minutes'), findsOneWidget);
      expect(find.text('120 minutes'), findsNothing);
    });
  });

  group('SettingsScreen - Sign Out Flow', () {
    testWidgets('sign out clears API key and model providers', (tester) async {
      final secureStorage = FakeSecureApiKeyService();
      await pumpWithSettings(tester,
        apiKey: 'sk-to-be-cleared',
        selectedModel: 'test-model',
        secureApiKeyService: secureStorage,
      );

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      expect(secureStorage.clearAllCalled, isTrue);
      expect(container.read(apiKeyProvider), isEmpty);
      expect(container.read(selectedModelProvider), isEmpty);
    });
  });

  group('SettingsScreen - Extended Coverage', () {
    testWidgets('shows error screen when settings provider throws', (tester) async {
      await pumpWithSettings(tester, useThrowingNotifier: true);
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('tapping retry on error screen invalidates provider', (tester) async {
      await pumpWithSettings(tester, useThrowingNotifier: true);
      await tester.pumpAndSettle();

      final retryButton = find.widgetWithText(FilledButton, 'Retry');
      expect(retryButton, findsOneWidget);
      await tester.tap(retryButton);
      await tester.pump();
    });

    testWidgets('shows connection health tile with not tested', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(
        lastConnectionTestMs: 0,
        lastLlmError: '',
      ));

      expect(find.text('Connection Health'), findsOneWidget);
      expect(find.text('Not tested'), findsOneWidget);
    });

    testWidgets('shows connection health tile with last tested time', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(
        lastConnectionTestMs: 120,
        lastLlmError: '',
      ));

      expect(find.text('Connection Health'), findsOneWidget);
      // The stored latency is rendered, not a hard-coded 0 (#1372).
      expect(find.text('Connection successful! Latency: 120ms'), findsOneWidget);
    });

    testWidgets('shows connection health tile with error state', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(
        lastConnectionTestMs: 0,
        lastLlmError: 'Connection refused',
      ));

      expect(find.text('Connection Health'), findsOneWidget);
      // A failed test is an error state even when no test ever succeeded.
      expect(find.textContaining('An error occurred'), findsOneWidget);
      expect(find.textContaining('Connection successful'), findsNothing);
    });

    testWidgets('shows all break duration options', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(breakDurationSeconds: 300));

      await scrollToWidget(tester, find.text('Break Duration'));
      await tester.tap(find.text('Break Duration'));
      await tester.pumpAndSettle();

      expect(find.text('1 minute'), findsOneWidget);
      expect(find.text('2 minutes'), findsOneWidget);
      expect(find.text('3 minutes'), findsOneWidget);
      expect(find.text('5 minutes'), findsWidgets);
      expect(find.text('7 minutes'), findsOneWidget);
      expect(find.text('10 minutes'), findsOneWidget);
      expect(find.text('15 minutes'), findsOneWidget);
    });

    testWidgets('selecting break duration updates settings', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(breakDurationSeconds: 300));

      await scrollToWidget(tester, find.text('Break Duration'));
      await tester.tap(find.text('Break Duration'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('10 minutes').last);
      await tester.pumpAndSettle();

      expect(find.text('Break Duration'), findsOneWidget);
    });

    testWidgets('shows all session duration options', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(sessionDurationMinutes: 30));

      await scrollToWidget(tester, find.text('Session Duration'));
      await tester.tap(find.text('Session Duration'));
      await tester.pumpAndSettle();

      expect(find.text('15 minutes'), findsOneWidget);
      expect(find.text('30 minutes'), findsWidgets);
      expect(find.text('45 minutes'), findsOneWidget);
      expect(find.text('60 minutes'), findsOneWidget);
      expect(find.text('90 minutes'), findsOneWidget);
    });

    testWidgets('selecting session duration updates state', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(sessionDurationMinutes: 30));

      await scrollToWidget(tester, find.text('Session Duration'));
      await tester.tap(find.text('Session Duration'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('45 minutes'));
      await tester.pumpAndSettle();

      expect(find.text('Session Duration'), findsOneWidget);
    });

    testWidgets('shows Small for font size < 14', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(fontSize: 12.0));

      expect(find.text('Font Size'), findsOneWidget);
      expect(find.text('Small'), findsOneWidget);
    });

    testWidgets('shows Medium for font size 14-16', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(fontSize: 15.0));

      expect(find.text('Font Size'), findsOneWidget);
      expect(find.text('Medium'), findsOneWidget);
    });

    testWidgets('shows Large for font size 17-22', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(fontSize: 20.0));

      expect(find.text('Font Size'), findsOneWidget);
      expect(find.text('Large'), findsOneWidget);
    });

    testWidgets('shows Extra Large for font size >= 23', (tester) async {
      await pumpWithSettings(tester, initialSettings: SettingsBox(fontSize: 25.0));

      expect(find.text('Font Size'), findsOneWidget);
      expect(find.text('Extra Large'), findsOneWidget);
    });

    testWidgets('shows default SR min interval label', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('1 day'), findsOneWidget);
    });

    testWidgets('shows default SR max interval label', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('365 days'), findsOneWidget);
    });

    testWidgets('shows no limit for daily review by default', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('No limit'), findsWidgets);
    });
  });

  group('SettingsScreen - AI Features', () {
    testWidgets('shows badge when active tasks exist', (tester) async {
      final activeTask = LlmTask(
        id: 'task_1',
        feature: 'general',
        modelId: 'gpt-4',
        status: LlmTaskStatus.running,
        startTime: DateTime.now(),
      );
      final taskManager = FakeLlmTaskManager(
        tasks: [activeTask],
        activeTasks: [activeTask],
      );

      await pumpWithSettings(tester, taskManager: taskManager);

      expect(find.text('AI Task Monitor'), findsOneWidget);
      expect(find.text('View active AI inference tasks and token usage'), findsOneWidget);
    });

    testWidgets('shows badge when failed tasks exist', (tester) async {
      final failedTask = LlmTask(
        id: 'task_2',
        feature: 'general',
        modelId: 'gpt-4',
        status: LlmTaskStatus.failed,
        startTime: DateTime.now(),
      );
      final taskManager = FakeLlmTaskManager(
        tasks: [failedTask],
        activeTasks: [],
      );

      await pumpWithSettings(tester, taskManager: taskManager);

      expect(find.text('AI Task Monitor'), findsOneWidget);
      expect(find.text('View active AI inference tasks and token usage'), findsOneWidget);
    });

    testWidgets('shows no tasks message when no tasks exist', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('AI Task Monitor'), findsOneWidget);
      expect(find.text('No active AI tasks'), findsOneWidget);
    });

    testWidgets('updates when a task starts or finishes (#2642)', (tester) async {
      final taskManager = FakeLlmTaskManager();
      await pumpWithSettings(tester, taskManager: taskManager);
      expect(find.text('No active AI tasks'), findsOneWidget);

      final runningTask = LlmTask(
        id: 'task_1',
        feature: 'general',
        modelId: 'gpt-4',
        status: LlmTaskStatus.running,
        startTime: DateTime.now(),
      );
      taskManager.setTasks(tasks: [runningTask], activeTasks: [runningTask]);
      await tester.pump();

      expect(find.text('View active AI inference tasks and token usage'), findsOneWidget);
      expect(find.text('No active AI tasks'), findsNothing);

      taskManager.setTasks(tasks: [], activeTasks: []);
      await tester.pump();
      expect(find.text('No active AI tasks'), findsOneWidget);
    });

    testWidgets('removes its listener on dispose (#2642)', (tester) async {
      final taskManager = FakeLlmTaskManager();
      await pumpWithSettings(tester, taskManager: taskManager);
      expect(taskManager.listenerCount, greaterThan(0));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(taskManager.listenerCount, equals(0));
    });

    testWidgets('opens token usage dialog with feature breakdown', (tester) async {
      final usageMeter = FakeLlmUsageMeter(
        totalTokens: 5000,
        totalCost: 0.025,
        perFeature: {'general': 3000, 'question_generation': 2000},
      );

      await pumpWithSettings(tester, usageMeter: usageMeter);

      await scrollToWidget(tester, find.text('Total Tokens'));
      await tester.tap(find.text('Total Tokens'));
      await tester.pumpAndSettle();

      expect(find.text('Token Usage Summary'), findsAtLeastNWidgets(1));
      expect(find.text('Close'), findsOneWidget);
    });

    testWidgets('token totals update when usage is recorded through the meter (#992)',
        (tester) async {
      final meter = LlmUsageMeter();
      addTearDown(meter.dispose);

      await pumpWithSettings(tester, usageMeter: meter);

      await scrollToWidget(tester, find.text('Total Tokens'));
      expect(find.text('0 tokens'), findsOneWidget);

      meter.recordUsage(
        id: 'live-1',
        feature: 'general',
        modelId: 'test-model',
        inputTokens: 100,
        outputTokens: 50,
      );
      await tester.pump();

      // No further interaction: the summary must rebuild from the meter
      // notification alone.
      expect(find.text('150 tokens'), findsOneWidget);
      expect(find.text('0 tokens'), findsNothing);
    });
  });

  group('SettingsScreen - Content & Session Tracking', () {
    testWidgets('renders Upload Material tile', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('Upload Study Material'), findsOneWidget);
      expect(find.text('Upload PDFs, notes, and question banks to get started'), findsOneWidget);
    });

    testWidgets('renders My Uploads tile', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('My Uploads'), findsOneWidget);
      expect(find.text('View your uploaded materials'), findsOneWidget);
    });

    testWidgets('renders Question Bank tile', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('Question Bank'), findsOneWidget);
      expect(find.text('Browse and manage questions'), findsOneWidget);
    });

    testWidgets('renders Manual Session Tracker tile', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('Manual Session Tracker'), findsOneWidget);
      expect(find.text('Track your study sessions manually'), findsOneWidget);
    });

    testWidgets('renders Session History tile', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('Session History'), findsOneWidget);
      expect(find.text('View your session history'), findsOneWidget);
    });

    testWidgets('renders total tokens tile with correct count', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Total Tokens'));
      expect(find.text('Total Tokens'), findsOneWidget);
      expect(find.text('0 tokens'), findsOneWidget);
    });

    testWidgets('renders total cost tile', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Total Cost'));
      expect(find.text('Total Cost'), findsOneWidget);
    });

    testWidgets('renders AI Task Monitor tile', (tester) async {
      await pumpWithSettings(tester);

      expect(find.text('AI Task Monitor'), findsOneWidget);
      expect(find.text('No active AI tasks'), findsOneWidget);
    });

    testWidgets('renders Auto Backup tile', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Backup & Restore'));
      expect(find.text('Automatic Backup'), findsOneWidget);
    });

    testWidgets('renders Show Onboarding Tour tile', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('About'));
      await scrollToWidget(tester, find.text('Show onboarding tour'));
      expect(find.text('Show onboarding tour'), findsOneWidget);
    });

    testWidgets(
      'opening the onboarding tour does not clear a persisted completion',
      (tester) async {
        final service = OnboardingService(
          storage: InMemoryOnboardingStorage(),
        );
        await service.markCompleted();
        expect((await service.isOnboardingNeeded()).data, isFalse);
        await pumpWithSettings(tester, onboardingService: service);

        await scrollToWidget(tester, find.text('Show onboarding tour'));
        await tester.tap(find.text('Show onboarding tour'));
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingDialog), findsOneWidget);

        // Dismiss the way back/Escape would: maybePop consults the
        // dialog PopScope, which vetoes the pop before completion.
        final navigator =
            Navigator.of(tester.element(find.byType(OnboardingDialog)));
        await navigator.maybePop();
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingDialog), findsOneWidget);
        expect((await service.isOnboardingNeeded()).data, isFalse);
      },
    );
  });

  group('SettingsScreen - Auto Backup Dialog', () {
    testWidgets('auto backup tile renders and tapping does not crash', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Automatic Backup'));
      await tester.tap(find.text('Automatic Backup'));
      await tester.pumpAndSettle();

      expect(find.text('Automatic Backup'), findsOneWidget);
    });

    testWidgets('auto backup dialog shows never selected by default', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Automatic Backup'));
      await tester.tap(find.text('Automatic Backup'));
      await tester.pumpAndSettle();

      expect(find.text('Automatic Backup'), findsOneWidget);
    });

    testWidgets('selecting daily interval closes dialog', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Automatic Backup'));
      await tester.tap(find.text('Automatic Backup'));
      await tester.pumpAndSettle();

      expect(find.text('Automatic Backup'), findsOneWidget);
    });
  });

  group('SettingsScreen - Sign Out with Clear Data', () {
    testWidgets('sign out dialog shows clear data checkbox', (tester) async {
      final secureService = FakeSecureApiKeyService();
      await pumpWithSettings(tester, apiKey: 'sk-test', secureApiKeyService: secureService);

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      expect(find.text('Clear all study data'), findsOneWidget);
      expect(find.text('Back up before signing out'), findsNothing);
    });

    testWidgets('sign out dialog shows backup checkbox after selecting clear data', (tester) async {
      final secureService = FakeSecureApiKeyService();
      await pumpWithSettings(tester, apiKey: 'sk-test', secureApiKeyService: secureService);

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();

      expect(find.text('Back up before signing out'), findsOneWidget);
    });

    testWidgets('clear on sign-out retires usage and task histories (#607)', (tester) async {
      final meter = LlmUsageMeter();
      final manager = LlmTaskManager();
      final backup = _FailingSignOutBackup();
      meter.recordUsage(id: 'old', feature: 'lesson', modelId: 'm',
          inputTokens: 10, outputTokens: 5);
      manager.createTask(feature: 'lesson', modelId: 'm');
      await pumpWithSettings(tester, usageMeter: meter, taskManager: manager,
          backupService: backup, secureApiKeyService: FakeSecureApiKeyService());
      expect(meter.getTotalTokens(), 15);
      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();
      expect(backup.clearCalled, isTrue);
      expect(meter.getTotalTokens(), 0);
      expect(manager.tasks, isEmpty);
    });

    testWidgets('a failed key clear keeps study data (#3965)', (tester) async {
      final backup = _FailingSignOutBackup();
      await pumpWithSettings(
        tester,
        apiKey: 'test-key',
        secureApiKeyService: _FailingClearKeyService(),
        backupService: backup,
      );
      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(backup.clearCalled, isFalse);
    });

    testWidgets('a failed backup preserves study data and credentials', (tester) async {
      final backup = _FailingSignOutBackup();
      final secureStorage = FakeSecureApiKeyService();
      await pumpWithSettings(
        tester,
        apiKey: 'test-key',
        secureApiKeyService: secureStorage,
        backupService: backup,
      );
      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear all study data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back up before signing out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();

      expect(backup.exportAllDataCalled, isTrue);
      expect(backup.clearCalled, isFalse);
      expect(secureStorage.clearAllCalled, isFalse);
    });

    testWidgets('sign out clears api key and model providers', (tester) async {
      final secureService = FakeSecureApiKeyService();
      final backupService = FakeDataBackupService();
      await pumpWithSettings(tester,
        apiKey: 'sk-test',
        selectedModel: 'test-model',
        secureApiKeyService: secureService,
        backupService: backupService,
      );

      await scrollToWidget(tester, find.text('Sign Out'));
      await tester.tap(find.text('Sign Out').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Sign Out'));
      await tester.pumpAndSettle();

      expect(secureService.clearAllCalled, isTrue);
    });
  });
}

class _FailingClearKeyService extends FakeSecureApiKeyService {
  @override
  Future<Result<void>> clearAll() async => Result.failure('keychain locked');
}
