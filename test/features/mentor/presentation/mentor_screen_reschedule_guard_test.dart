import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/mentor/services/mentor_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'mentor_screen_test_helpers.dart';

/// Mentor service whose reschedule stays in flight until the test completes
/// it, so a double tap can be observed while the first call is running.
class _FakeMentorService extends MentorService {
  _FakeMentorService({required super.plannerService})
      : super(
          database: fakeMentorDatabaseService(),
          llmService: FakeLlmService(),
          masteryService: FakeMasteryGraphService(),
          progressTracker: FakeProgressTracker(),
          modelId: 'test-model',
          studentId: 'test-student',
          nudgeRepo: FakeNudgeRepo(),
          sessionRepository: FakeSessionRepo(),
          localeName: 'en',
        );

  final Completer<Result<String>> _rescheduleResult = Completer();
  int rescheduleCallCount = 0;

  @override
  Future<Result<String>> suggestReschedule(String sessionId) {
    rescheduleCallCount++;
    return _rescheduleResult.future;
  }

  void completeReschedule() =>
      _rescheduleResult.complete(Result.success('Rescheduled'));
}

void main() {
  Session lesson() => Session(
        id: 'lesson-1',
        studentId: 'test-student',
        type: SessionType.tutoring,
        topicId: 'algebra',
        startTime: DateTime(2027, 1, 15, 14),
      );

  testWidgets(
      'double tap on Reschedule runs one reschedule and disables the button',
      (tester) async {
    final planner = FakePlannerService(lessons: [lesson()]);
    final service = _FakeMentorService(plannerService: planner);
    await tester.pumpWidget(
      buildMentorTestApp(plannerService: planner, mentorService: service),
    );
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('en'));
    final button = find.widgetWithText(TextButton, l10n.rescheduleLesson);
    expect(button, findsOneWidget);

    await tester.tap(button);
    await tester.pump();

    expect(service.rescheduleCallCount, 1);
    expect(
      tester.widget<TextButton>(button).onPressed,
      isNull,
      reason: 'the button is disabled while the reschedule is in flight',
    );

    await tester.tap(button, warnIfMissed: false);
    await tester.pump();

    expect(service.rescheduleCallCount, 1,
        reason: 'the second tap must not reach the service');

    service.completeReschedule();
    await tester.pumpAndSettle();

    expect(tester.widget<TextButton>(button).onPressed, isNotNull,
        reason: 'the button is enabled again after the call settles');
    expect(find.text('Rescheduled'), findsOneWidget,
        reason: 'the tap sequence produced exactly one mentor message');
  });
}
