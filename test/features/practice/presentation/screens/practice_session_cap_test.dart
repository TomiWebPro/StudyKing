import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';

final _l10n = AppLocalizationsEn();

class _MutableClock implements Clock {
  DateTime _now;
  _MutableClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration d) => _now = _now.add(d);
}

/// The repository is never touched: every cap method is overridden.
class _StubTimerService extends StudyTimerService {
  _StubTimerService() : super(repository: SessionRepository());
}

class _FakeCapGuard extends StudyCapGuard {
  _FakeCapGuard({Result<StudyCapStartDecision>? start, Result<bool>? mid})
    : startResult = start ?? Result.success(StudyCapStartDecision.disabled),
      midResult = mid ?? Result.success(false),
      super(timerService: _StubTimerService());

  Result<StudyCapStartDecision> startResult;
  Result<bool> midResult;
  int startChecks = 0;
  int midChecks = 0;
  Duration? lastElapsed;

  @override
  Future<Result<StudyCapStartDecision>> checkBeforeStart({
    int additionalMinutes = 0,
  }) async {
    startChecks++;
    return startResult;
  }

  @override
  Future<Result<bool>> isMidSessionCapExceeded({
    Duration currentSessionElapsed = Duration.zero,
  }) async {
    midChecks++;
    lastElapsed = currentSessionElapsed;
    return midResult;
  }
}

/// Counts mastery writes so a test can prove none happens while the cap
/// dialog is pending.
class _CountingMasteryRecorder extends FakeMasteryRecorder {
  int attempts = 0;

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
    String? attemptId,
  }) async {
    attempts++;
    return Result.success(null);
  }
}

Future<void> _openSession(WidgetTester tester) async {
  await tester.tap(find.text('Open Session'));
  await tester.pumpAndSettle();
}

/// Keeps the exit path from touching real plan storage.
class _NoopPlanOrchestrator extends PlanAdherenceOrchestrator {
  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
    Set<AdherenceDimension>? reportedDimensions,
  }) async => Result.success(null);
}

void main() {
  testWidgets('an exhausted cap warns before any answer is written', (
    tester,
  ) async {
    final mastery = _CountingMasteryRecorder();
    final guard = _FakeCapGuard(
      start: Result.success(
        const StudyCapStartDecision(remainingMinutes: 0, capReached: true),
      ),
    );

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        masteryRecorder: mastery,
        capGuard: guard,
      ),
    );
    await _openSession(tester);

    expect(find.text(_l10n.dailyCapWarningTitle), findsOneWidget);
    expect(guard.startChecks, 1);
    expect(
      mastery.attempts,
      0,
      reason: 'the cap dialog must be up before any mastery write',
    );
  });

  testWidgets('declining the cap warning leaves the practice session', (
    tester,
  ) async {
    final guard = _FakeCapGuard(
      start: Result.success(
        const StudyCapStartDecision(remainingMinutes: 0, capReached: true),
      ),
    );

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        capGuard: guard,
      ),
    );
    await _openSession(tester);

    await tester.tap(find.text(_l10n.cancel));
    await tester.pumpAndSettle();

    expect(
      find.text('Open Session'),
      findsOneWidget,
      reason: 'cancelling the cap warning must not keep studying',
    );
  });

  testWidgets('a failed cap read asks instead of being treated as no cap', (
    tester,
  ) async {
    final guard = _FakeCapGuard(start: Result.failure('stats unavailable'));

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        capGuard: guard,
      ),
    );
    await _openSession(tester);

    expect(find.text(_l10n.somethingWentWrong), findsOneWidget);

    // The student retries once the read recovers.
    guard.startResult = Result.success(StudyCapStartDecision.disabled);
    await tester.tap(find.text(_l10n.retry));
    await tester.pumpAndSettle();

    expect(find.text(_l10n.dailyCapWarningTitle), findsNothing);
    expect(
      find.text('Q1'),
      findsOneWidget,
      reason: 'a successful retry lets the session continue',
    );
  });

  testWidgets('crossing the cap mid-session raises the daily-limit dialog', (
    tester,
  ) async {
    final clock = _MutableClock(DateTime(2026, 1, 1, 12));
    final guard = _FakeCapGuard(mid: Result.success(true));

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        clock: clock,
        capGuard: guard,
      ),
    );
    await _openSession(tester);

    clock.advance(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();

    expect(find.text(_l10n.dailyLimitReached), findsOneWidget);
    expect(guard.midChecks, 1);
    expect(guard.lastElapsed, isNotNull);
    expect(guard.lastElapsed!.inSeconds, greaterThanOrEqualTo(60));
  });

  testWidgets('continuing past the cap keeps the session running', (
    tester,
  ) async {
    final clock = _MutableClock(DateTime(2026, 1, 1, 12));
    final guard = _FakeCapGuard(mid: Result.success(true));

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        clock: clock,
        capGuard: guard,
      ),
    );
    await _openSession(tester);

    clock.advance(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.text(_l10n.dailyLimitReached), findsOneWidget);

    await tester.tap(find.text(_l10n.continueAnyway));
    await tester.pump();

    expect(find.text(_l10n.dailyLimitReached), findsNothing);
    expect(find.text('Q1'), findsOneWidget);
  });

  testWidgets('a failed mid-session read fails closed with retry or end', (
    tester,
  ) async {
    final clock = _MutableClock(DateTime(2026, 1, 1, 12));
    final guard = _FakeCapGuard(mid: Result.failure('stats unavailable'));

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        clock: clock,
        capGuard: guard,
      ),
    );
    await _openSession(tester);

    clock.advance(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();

    expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
    expect(find.text(_l10n.retry), findsOneWidget);
    expect(find.text(_l10n.endSession), findsOneWidget);
  });

  testWidgets('continuing past an exhausted cap starts the practice', (
    tester,
  ) async {
    final guard = _FakeCapGuard(
      start: Result.success(
        const StudyCapStartDecision(remainingMinutes: 0, capReached: true),
      ),
    );

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        capGuard: guard,
      ),
    );
    await _openSession(tester);
    expect(find.text(_l10n.dailyCapWarningTitle), findsOneWidget);

    await tester.tap(find.text(_l10n.continueAnyway));
    await tester.pumpAndSettle();

    expect(find.text(_l10n.dailyCapWarningTitle), findsNothing);
    expect(find.text('Q1'), findsOneWidget);
  });

  testWidgets('ending from the mid-session dialog saves and leaves', (
    tester,
  ) async {
    final clock = _MutableClock(DateTime(2026, 1, 1, 12));
    final sessionRepo = FakeSessionRepository();
    final guard = _FakeCapGuard(mid: Result.success(true));

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        clock: clock,
        capGuard: guard,
        sessionRepo: sessionRepo,
        planOrchestrator: _NoopPlanOrchestrator(),
      ),
    );
    await _openSession(tester);

    clock.advance(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.text(_l10n.dailyLimitReached), findsOneWidget);

    await tester.tap(find.text(_l10n.endSession));
    await tester.pumpAndSettle();

    expect(
      find.text('Open Session'),
      findsOneWidget,
      reason: 'ending the session leaves it without a second confirm',
    );
    expect(
      sessionRepo.sessions,
      hasLength(1),
      reason: 'the ended session is saved before leaving',
    );
  });

  testWidgets('the mid-session throttle re-arms after Practice Again', (
    tester,
  ) async {
    final clock = _MutableClock(DateTime(2026, 1, 1, 12));
    final guard = _FakeCapGuard(mid: Result.success(true));

    await tester.pumpWidget(
      sessionApp(
        result: Result.success([
          question(
            id: 'q1',
            text: 'Q1',
            type: QuestionType.typedAnswer,
            markschemeText: 'a',
          ),
        ]),
        clock: clock,
        capGuard: guard,
      ),
    );
    await _openSession(tester);

    // First period crosses the cap once.
    clock.advance(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.text(_l10n.dailyLimitReached), findsOneWidget);
    await tester.tap(find.text(_l10n.continueAnyway));
    await tester.pumpAndSettle();
    expect(guard.midChecks, 1);

    // Finish the one-question session and start a new period.
    await tester.enterText(find.byType(TextField).first, 'a');
    await tester.pump();
    await tester.ensureVisible(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(_l10n.next));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.next));
    await tester.pumpAndSettle();
    expect(find.text(_l10n.practiceComplete), findsOneWidget);
    await tester.tap(find.text(_l10n.practiceAgain));
    await tester.pumpAndSettle();

    // A second minute in the new period must trigger a second check: the
    // previous period's checkpoint must not suppress it.
    clock.advance(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(find.text(_l10n.dailyLimitReached), findsOneWidget);
    expect(guard.midChecks, 2);
  });
}
