import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'settings_screen_test_helpers.dart';

class _SpyAttemptRepo extends AttemptRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(
      String studentId) async =>
      Result.success([]);
}

class _SpyTracker extends StudyProgressTracker {
  _SpyTracker()
      : super(
          attemptRepo: _SpyAttemptRepo(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(
      String studentId) async {
    return Result.success({
      'accuracy': 80,
      'totalStudyTimeHours': 3.5,
      'weeklyActivity': 25,
      'topicsStudied': 10,
      'correctAttempts': 40,
      'totalAttempts': 50,
    });
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(
      String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(
      String studentId) async {
    return Result.success([]);
  }
}

class _SpyMastery extends MasteryGraphService {
  final List<MasteryState> topicsNeedingReview = [];

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId,
      {String? subjectId}) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
      String studentId) async {
    return Result.success(topicsNeedingReview);
  }
}

class _SpyNudgeRepo extends EngagementNudgeRepository {
  final List<EngagementNudgeModel> _nudges = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    _nudges.add(model);
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(
      String studentId) async {
    return Result.success(
        _nudges.where((n) => n.studentId == studentId).toList());
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.success(_nudges
        .where((n) => n.studentId == studentId && n.nudgeType == nudgeType)
        .toList());
  }
}

class _SpyNotifications extends NotificationService {
  final List<String> revisionTopicNames = [];
  int initCount = 0;
  final List<int> cancelledIds = [];

  @override
  Future<Result<void>> init({Function(String?)? onNotificationTap}) async {
    initCount++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showDailyReminder({
    required int id,
    required String title,
    required String body,
    required TimeOfDay remindAt,
    String? payload,
  }) async =>
      Result.success(null);

  @override
  Future<Result<void>> cancelNotification(int id) async {
    cancelledIds.add(id);
    return Result.success(null);
  }

  @override
  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    required int daysSinceLastPractice,
  }) async {
    revisionTopicNames.add(topicName);
    return Result.success(null);
  }
}

/// Scheduler spy that records the settings-action contract: the tile must
/// configure the scheduler with the current settings before running the
/// manual check, so an otherwise unconfigured instance cannot ignore the
/// notification toggles.
class _SpyScheduler extends EngagementScheduler {
  final List<String> calls = [];
  SettingsBox? appliedSettings;

  _SpyScheduler({
    required super.tracker,
    required super.masteryService,
    required super.notificationService,
    required super.nudgeRepository,
  }) : super(l10n: lookupAppLocalizations(const Locale('en')));

  @override
  Future<Result<void>> updateSettings(SettingsBox settingsBox) async {
    calls.add('updateSettings');
    appliedSettings = settingsBox;
    return super.updateSettings(settingsBox);
  }

  @override
  Future<Result<void>> runDailyChecksNow() async {
    calls.add('runDailyChecksNow');
    final result = await super.runDailyChecksNow();
    calls.add('runDailyChecksDone');
    return result;
  }
}

_SpyScheduler _buildSpy(_SpyNotifications notif, _SpyMastery mastery) {
  return _SpyScheduler(
    tracker: _SpyTracker(),
    masteryService: mastery,
    notificationService: notif,
    nudgeRepository: _SpyNudgeRepo(),
  );
}

_SpyMastery _masteryWithStaleTopic(String topicId) {
  final mastery = _SpyMastery()
    ..topicsNeedingReview.add(MasteryState(
      studentId: 'test-student',
      topicId: topicId,
      lastAttempt: DateTime.now().subtract(const Duration(days: 5)),
      lastUpdated: DateTime.now().subtract(const Duration(days: 5)),
    ));
  return mastery;
}

Future<void> _tapCheckNudgesNow(WidgetTester tester) async {
  final tile = find.text('Check Nudges Now');
  await scrollToWidget(tester, tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  // Poll for the confirmation snackbar: the manual check is async, and a
  // single fixed pump either catches the run mid-flight or (via
  // pumpAndSettle) runs out the snackbar's display timer before asserting.
  for (var i = 0;
      i < 40 && find.text('Nudge check complete').evaluate().isEmpty;
      i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('SettingsScreen - check nudges now (issue #158)', () {
    testWidgets(
      'configures the scheduler before running, so disabled revision '
      'reminders stay silent',
      (tester) async {
        final notif = _SpyNotifications();
        final spy = _buildSpy(notif, _masteryWithStaleTopic('topic-toggle'));
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            revisionRemindersEnabled: false,
            // The weekly digest reads the Hive settings box directly; it is
            // covered by unit tests. Disabled here so the widget test stays
            // independent of Hive initialization.
            weeklyDigestEnabled: false,
          ),
          scheduler: spy,
        );

        await _tapCheckNudgesNow(tester);

        expect(spy.calls,
            ['updateSettings', 'runDailyChecksNow', 'runDailyChecksDone']);
        expect(spy.appliedSettings?.revisionRemindersEnabled, isFalse);
        expect(notif.revisionTopicNames, isEmpty);
        expect(find.text('Nudge check complete'), findsOneWidget);
        // Dismiss the confirmation snackbar so no timer is pending.
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'delivers the revision notification when the toggle is on',
      (tester) async {
        final notif = _SpyNotifications();
        final spy = _buildSpy(notif, _masteryWithStaleTopic('topic-allowed'));
        await pumpWithSettings(
          tester,
          initialSettings: SettingsBox(
            revisionRemindersEnabled: true,
            // The weekly digest reads the Hive settings box directly; it is
            // covered by unit tests. Disabled here so the widget test stays
            // independent of Hive initialization.
            weeklyDigestEnabled: false,
          ),
          scheduler: spy,
        );

        await _tapCheckNudgesNow(tester);

        expect(spy.calls,
            ['updateSettings', 'runDailyChecksNow', 'runDailyChecksDone']);
        expect(notif.revisionTopicNames, hasLength(1));
        expect(find.text('Nudge check complete'), findsOneWidget);
        // Dismiss the confirmation snackbar so no timer is pending.
        await tester.pumpAndSettle();
      },
    );
  });
}
