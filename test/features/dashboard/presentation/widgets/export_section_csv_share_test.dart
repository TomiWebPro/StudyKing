import 'dart:convert';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/progress_export_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/dashboard/presentation/widgets/export_section.dart';
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Captures the [ShareParams] the dashboard export hands to share_plus.
class _CapturingSharePlatform extends SharePlatform {
  final calls = <ShareParams>[];

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    return const ShareResult('shared', ShareResultStatus.success);
  }
}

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
        'planAdherence': <String, dynamic>{},
        'masteryImprovement': <String, dynamic>{},
      });
}

/// Spanish-accented CSV so the tests prove the shared bytes survive.
const _comprehensiveCsv = 'badge,description\n1,¡Respondió su primera pregunta!';
const _progressCsv = 'progress,data\n2,¿Cuánto es 2+2?';

class _FakeProgressTracker extends StudyProgressTracker {
  _FakeProgressTracker()
      : super(
          attemptRepo: _FakeAttemptRepo(),
          masteryService: _FakeMasteryGraphService(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<String>> exportProgressCSV(String studentId) async =>
      Result.success(_progressCsv);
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
      Result.success(_comprehensiveCsv);
}

Widget _buildTestApp(Widget child) {
  return ProviderScope(
    overrides: [
      dashboardStudyProgressTrackerProvider
          .overrideWithValue(_FakeProgressTracker()),
      dashboardInstrumentationServiceProvider
          .overrideWithValue(_FakeInstrumentation()),
      dashboardExportServiceProvider.overrideWithValue(_FakeExportService()),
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
  late _CapturingSharePlatform sharePlatform;

  setUpAll(() {
    // SharePlus binds to the platform on first use; install the capturing
    // fake before any widget shares.
    sharePlatform = _CapturingSharePlatform();
    SharePlatform.instance = sharePlatform;
  });

  setUp(() {
    sharePlatform.calls.clear();
  });

  Future<void> pumpSection(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _buildTestApp(const ExportSection(studentId: 'test-student')),
    );
    await tester.pumpAndSettle();
  }

  Future<List<int>> tapAndCapture(
    WidgetTester tester,
    String buttonLabel,
  ) async {
    await tester.tap(find.text(buttonLabel));
    await tester.pumpAndSettle();
    // Confirm the export in the confirmation dialog (its confirm button is a
    // FilledButton labelled "Export").
    await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    await tester.pumpAndSettle();
    // iPad refuses to open the sheet without somewhere to anchor it (#4235).
    expect(sharePlatform.calls.single.sharePositionOrigin!.isEmpty, isFalse);
    return sharePlatform.calls.single.files!.single.readAsBytes();
  }

  group('ExportSection CSV shares (#2406)', () {
    testWidgets('comprehensive CSV share is UTF-8 with exactly one BOM',
        (tester) async {
      await pumpSection(tester);

      final bytes = await tapAndCapture(tester, 'Export CSV');

      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(bytes.skip(3).take(3).toList(), isNot(equals([0xEF, 0xBB, 0xBF])));
      expect(utf8.decode(bytes.sublist(3)), _comprehensiveCsv);
    });

    testWidgets('progress CSV share is UTF-8 with exactly one BOM',
        (tester) async {
      await pumpSection(tester);

      final bytes = await tapAndCapture(tester, 'Export Progress CSV');

      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(bytes.skip(3).take(3).toList(), isNot(equals([0xEF, 0xBB, 0xBF])));
      expect(utf8.decode(bytes.sublist(3)), _progressCsv);
    });
  });

  group('ExportSection instrumentation share (#591)', () {
    testWidgets('the plain-text report is shared as .txt, not .json',
        (tester) async {
      await pumpSection(tester);

      final bytes = await tapAndCapture(tester, 'Progress Analytics');
      final file = sharePlatform.calls.single.files!.single;

      expect(sharePlatform.calls.single.fileNameOverrides!.single,
          matches(r'^studyking_instrumentation_\d+\.txt$'));
      expect(file.mimeType, 'text/plain');
      // The content really is the localized text report, not JSON.
      expect(utf8.decode(bytes), startsWith('=== Instrumentation Dashboard ==='));
    });
  });
}
