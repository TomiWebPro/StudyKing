import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/progress_export_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart';
import 'package:studyking/features/dashboard/presentation/widgets/export_section.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeAttemptRepo extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success([]);
}

class _FakeMasteryGraphService extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async =>
      Result.success([]);
}

class _FakeInstrumentation extends InstrumentationService {
  _FakeInstrumentation() : super(repository: null);

  @override
  Future<Result<Map<String, dynamic>>> getInstrumentationDashboard(
          String studentId) async =>
      Result.success({
        'generatedAt': DateTime.now().toIso8601String(),
        'planAdherence': {},
        'masteryImprovement': {},
      });
}

class _FailingInstrumentation extends InstrumentationService {
  _FailingInstrumentation() : super(repository: null);

  @override
  Future<Result<Map<String, dynamic>>> getInstrumentationDashboard(
          String studentId) async =>
      Result.failure('snapshot store unavailable');
}

class _FakeProgressTracker extends StudyProgressTracker {
  _FakeProgressTracker()
      : super(
          attemptRepo: _FakeAttemptRepo(),
          masteryService: _FakeMasteryGraphService(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<String>> exportProgressCSV(String studentId) async =>
      Result.success('progress,csv,data');

  @override
  Future<Result<String>> exportSessionHistoryCSV(String studentId) async =>
      Result.success('session,history,csv');
}

class _FailingProgressTracker extends StudyProgressTracker {
  _FailingProgressTracker()
      : super(
          attemptRepo: _FakeAttemptRepo(),
          masteryService: _FakeMasteryGraphService(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<String>> exportProgressCSV(String studentId) async =>
      Result.failure('simulated stats query failure');
}

class _FakeExportService extends ProgressExportService {
  _FakeExportService()
      : super(
          tracker: _FakeProgressTracker(),
          masteryService: _FakeMasteryGraphService(),
          attemptRepo: _FakeAttemptRepo(),
        );

  @override
  Future<Result<String>> exportComprehensiveCSV(String studentId,
          {AppLocalizations? l10n}) async =>
      Result.success('csv,data');

  @override
  Future<Result<List<int>>> exportComprehensivePDF(
          String studentId, AppLocalizations l10n) async =>
      Result.success([1, 2, 3]);

  @override
  Future<Result<String>> exportComprehensiveJSON(
          String studentId, AppLocalizations l10n) async =>
      Result.success('{}');
}

class _FailingExportService extends ProgressExportService {
  _FailingExportService()
      : super(
          tracker: _FakeProgressTracker(),
          masteryService: _FakeMasteryGraphService(),
          attemptRepo: _FakeAttemptRepo(),
        );

  @override
  Future<Result<String>> exportComprehensiveCSV(String studentId,
          {AppLocalizations? l10n}) async =>
      Result.failure('simulated CSV export failure');

  @override
  Future<Result<List<int>>> exportComprehensivePDF(
          String studentId, AppLocalizations l10n) async =>
      Result.failure('simulated PDF export failure');

  @override
  Future<Result<String>> exportComprehensiveJSON(
          String studentId, AppLocalizations l10n) async =>
      Result.failure('simulated JSON export failure');
}

/// Records the box set the backup widget decided to export (#1597).
class _FakeBackupService extends DataBackupService {
  _FakeBackupService({this.unreadableRecords = const {}});

  final Map<String, List<String>> unreadableRecords;
  final exportedBoxData = <Map<String, List<Map<String, dynamic>>>>[];

  @override
  Result<BackupSnapshot> collectAllBoxData({bool excludeSensitive = false}) {
    final snapshot = Result.success(
        BackupSnapshot(
          boxData: <String, List<Map<String, dynamic>>>{
            HiveBoxNames.settings: [
              {
                '_backupKey': 'settings',
                'themeMode': 2,
                'fontSize': 18.0,
                'apiKey': 'sk-inline',
                'backupApiKey': 'sk-inline-backup',
              },
              {'_backupKey': 'apiKey', '_backupValue': 'sk-default'},
            ],
            HiveBoxNames.subjects: [
              {'id': 'subject-1'},
            ],
          },
          skippedBoxes: const [],
          unreadableRecords: unreadableRecords,
        ),
      );
    if (excludeSensitive) {
      DataBackupService.stripSensitiveSettings(snapshot.data!.boxData);
    }
    return snapshot;
  }

  @override
  Future<Result<String>> exportAllData({
    required Map<String, List<Map<String, dynamic>>> boxData,
    String? filename,
    BackupDirectory outputDir = BackupDirectory.temporary,
    bool compress = true,
    String? encryptionPassword,
  }) async {
    // Record what was chosen, then stop before any file or share I/O.
    exportedBoxData.add(Map.of(boxData));
    return Result.failure('stopped by fake');
  }
}

Widget _buildTestApp(
  Widget child, {
  StudyProgressTracker? tracker,
  ProgressExportService? exportService,
  DataBackupService? backupService,
  InstrumentationService? instrumentation,
}) {
  return ProviderScope(
    overrides: [
      dashboardStudyProgressTrackerProvider.overrideWithValue(
        tracker ?? _FakeProgressTracker(),
      ),
      dashboardInstrumentationServiceProvider.overrideWithValue(
        instrumentation ?? _FakeInstrumentation(),
      ),
      dashboardExportServiceProvider.overrideWithValue(
        exportService ?? _FakeExportService(),
      ),
      if (backupService != null)
        dataBackupServiceProvider.overrideWithValue(backupService),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('ExportSection', () {
    for (final width in [375.0, 1200.0]) {
      testWidgets('one primary PDF action at $width', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_buildTestApp(
          const ExportSection(studentId: 'test-student'),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Export Full Progress Report'), findsOneWidget);
        expect(find.text('Export PDF'), findsOneWidget);
        expect(find.byIcon(Icons.picture_as_pdf), findsOneWidget);
        expect(find.ancestor(
          of: find.text('Export PDF'),
          matching: find.bySubtype<FilledButton>(),
        ), findsOneWidget);
      });
    }

    testWidgets('renders Export CSV button', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Export CSV'), findsOneWidget);
    });

    testWidgets(
        'export dialog describes the pending action and its confirm names it',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export CSV'));
      await tester.pumpAndSettle();

      // Imperative description of what is about to run...
      expect(
        find.text('Export your full progress report as CSV.'),
        findsOneWidget,
      );
      // ...never the past-tense success message.
      expect(
        find.text('Comprehensive progress report exported'),
        findsNothing,
      );
      // The confirm button names the action; the dialog no longer offers
      // the unrelated backup label.
      expect(find.widgetWithText(FilledButton, 'Export'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Export Backup'),
        findsNothing,
      );
    });

    testWidgets('renders Session History button', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Session History'), findsOneWidget);
    });

    testWidgets('renders Instrumentation button', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Progress Analytics'), findsOneWidget);
    });

    testWidgets('renders backup export button', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.backup), findsOneWidget);
    });

    testWidgets(
        'progress CSV export failure shows error SnackBar and does not share',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final shareCalls = <MethodCall>[];
      const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        shareChannel,
        (call) async {
          shareCalls.add(call);
          return 'dev.fluttercommunity.plus/share/success';
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, null));

      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
        tracker: _FailingProgressTracker(),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export Progress CSV'));
      await tester.pumpAndSettle();

      // Confirm the export in the confirmation dialog (dialog confirm is a
      // FilledButton; the section's own backup button is a TextButton).
      await tester.tap(find.widgetWithText(FilledButton, 'Export'));
      await tester.pumpAndSettle();

      // The share sheet must not open and the error SnackBar must be shown.
      expect(shareCalls, isEmpty);
      expect(find.text('Export failed: Something went wrong'), findsOneWidget);
    });

    // #2204: a failed comprehensive export must not look like a cancel.
    for (final label in ['Export CSV', 'Export PDF', 'JSON']) {
      testWidgets(
          '$label export failure shows error SnackBar and does not share',
          (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final shareCalls = <MethodCall>[];
        const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          shareChannel,
          (call) async {
            shareCalls.add(call);
            return 'dev.fluttercommunity.plus/share/success';
          },
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(shareChannel, null));

        await tester.pumpWidget(_buildTestApp(
          const ExportSection(studentId: 'test-student'),
          exportService: _FailingExportService(),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text(label));
        await tester.pumpAndSettle();

        // Confirm the export in the confirmation dialog.
        await tester.tap(find.widgetWithText(FilledButton, 'Export'));
        await tester.pumpAndSettle();

        expect(shareCalls, isEmpty);
        expect(
          find.text('Export failed: Something went wrong'),
          findsOneWidget,
        );
      });
    }

    testWidgets(
        'instrumentation export failure shows error SnackBar and does not share',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final shareCalls = <MethodCall>[];
      const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        shareChannel,
        (call) async {
          shareCalls.add(call);
          return 'dev.fluttercommunity.plus/share/success';
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, null));

      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
        instrumentation: _FailingInstrumentation(),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Progress Analytics'));
      await tester.pumpAndSettle();

      // Confirm the export in the confirmation dialog.
      await tester.tap(find.widgetWithText(FilledButton, 'Export'));
      await tester.pumpAndSettle();

      // A failed mastery snapshot must surface as an error, never as a
      // silently shared dashboard with zero topics (#1494).
      expect(shareCalls, isEmpty);
      expect(
        find.text('Export failed: Something went wrong'),
        findsOneWidget,
      );
    });

    // #1597: the dialog copy must match the box set actually exported.
    testWidgets(
        'backup warns about unreadable records and proceeds when confirmed',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final backupService = _FakeBackupService(
        unreadableRecords: {
          HiveBoxNames.sessions: ['bad-key'],
        },
      );
      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
        backupService: backupService,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export Backup'));
      await tester.pumpAndSettle();

      // Default choice excludes sensitive data, so the export starts right
      // away and must stop at the unreadable-record warning.
      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'These records could not be read and will be missing from this '
          'backup: sessions: bad-key. Export anyway?',
        ),
        findsOneWidget,
      );
      expect(backupService.exportedBoxData, isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backupService.exportedBoxData, hasLength(1));
    });

    testWidgets('backup dialog excludes settings box when exclusion is kept',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final backupService = _FakeBackupService();
      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
        backupService: backupService,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export Backup'));
      await tester.pumpAndSettle();

      // Default choice promises exclusion, so no plaintext-key warning.
      expect(
        find.text(
          'Sensitive data will be excluded: your API key, profile, mentor memory and chat history are left out, so restoring this backup will not bring them back.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Your API keys will be readable as plaintext in the backup file. Anyone with access to this file can use your API keys.',
        ),
        findsNothing,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backupService.exportedBoxData, hasLength(1));
      final exported = backupService.exportedBoxData.single;
      expect(exported.keys, contains(HiveBoxNames.subjects));
      // #2077: the settings box survives, but only credential material is
      // stripped - preferences must remain restorable.
      final settings = exported[HiveBoxNames.settings]!;
      expect(settings, isNotEmpty);
      expect(settings.first['themeMode'], 2);
      expect(settings.first['fontSize'], 18.0);
      expect(settings.first.containsKey('apiKey'), isFalse);
      expect(settings.first.containsKey('backupApiKey'), isFalse);
      expect(settings.any((r) => r['_backupKey'] == 'apiKey'), isFalse);
    });

    testWidgets('backup dialog includes settings box when sensitive data is kept',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final backupService = _FakeBackupService();
      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
        backupService: backupService,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export Backup'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Exclude sensitive data'));
      await tester.pumpAndSettle();

      // Copy now warns about plaintext API keys instead of promising exclusion.
      expect(
        find.text(
          'Sensitive data will be excluded: your API key, profile, mentor memory and chat history are left out, so restoring this backup will not bring them back.',
        ),
        findsNothing,
      );
      expect(
        find.text(
          'Your API keys will be readable as plaintext in the backup file. Anyone with access to this file can use your API keys.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backupService.exportedBoxData, hasLength(1));
      expect(
        backupService.exportedBoxData.single.keys,
        contains(HiveBoxNames.settings),
      );
    });

    testWidgets('backup export failure shows the failure in an error SnackBar',
        (tester) async {
      // Regression (#980): a Result.failure from exportAllData fell through
      // silently after the confirmation dialog closed.
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final backupService = _FakeBackupService();
      await tester.pumpWidget(_buildTestApp(
        const ExportSection(studentId: 'test-student'),
        backupService: backupService,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Export Backup'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Export Backup'));
      await tester.pumpAndSettle();

      expect(backupService.exportedBoxData, hasLength(1));
      expect(
        find.text('Failed to export backup: stopped by fake'),
        findsOneWidget,
      );
    });
  });
}
