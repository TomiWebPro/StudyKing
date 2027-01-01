import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/sessions/presentation/study_cap_enforcement.dart';
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

final _l10n = AppLocalizationsEn();

/// The repository is never touched: every cap method is overridden.
class _StubTimerService extends StudyTimerService {
  _StubTimerService() : super(repository: SessionRepository());
}

/// Hand-written fake whose queued results drive the dialog flows; the last
/// result repeats once the queue is exhausted.
class _FakeCapGuard extends StudyCapGuard {
  _FakeCapGuard({
    List<Result<StudyCapStartDecision>>? startResults,
    List<Result<bool>>? midResults,
  }) : _startResults =
           startResults ?? [Result.success(StudyCapStartDecision.disabled)],
       _midResults = midResults ?? [Result.success(false)],
       super(timerService: _StubTimerService());

  final List<Result<StudyCapStartDecision>> _startResults;
  final List<Result<bool>> _midResults;

  Result<StudyCapStartDecision> _nextStart() => _startResults.length > 1
      ? _startResults.removeAt(0)
      : _startResults.first;

  Result<bool> _nextMid() =>
      _midResults.length > 1 ? _midResults.removeAt(0) : _midResults.first;

  @override
  Future<Result<StudyCapStartDecision>> checkBeforeStart({
    int additionalMinutes = 0,
  }) async => _nextStart();

  @override
  Future<Result<bool>> isMidSessionCapExceeded({
    Duration currentSessionElapsed = Duration.zero,
  }) async => _nextMid();
}

/// One enforcement run: the in-flight future plus its eventual outcome.
class _Run {
  Future<bool> pending = Future.value(false);
  bool? outcome;
}

/// Pumps a one-button app that runs [action] on tap, then taps it.
Future<_Run> _run(
  WidgetTester tester,
  Future<bool> Function(BuildContext) action,
) async {
  final run = _Run();
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () {
                run.pending = action(context);
                unawaited(run.pending.then((value) => run.outcome = value));
              },
              child: const Text('run'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('run'));
  await tester.pumpAndSettle();
  return run;
}

void main() {
  group('enforceStudyCapBeforeStart', () {
    testWidgets('allows the start without a dialog when under the cap', (
      tester,
    ) async {
      final run = await _run(
        tester,
        (context) =>
            enforceStudyCapBeforeStart(context, guard: _FakeCapGuard()),
      );
      await run.pending;

      expect(run.outcome, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('warns and returns false when the student cancels', (
      tester,
    ) async {
      final run = await _run(
        tester,
        (context) => enforceStudyCapBeforeStart(
          context,
          guard: _FakeCapGuard(
            startResults: [
              Result.success(
                const StudyCapStartDecision(
                  remainingMinutes: 0,
                  capReached: true,
                ),
              ),
            ],
          ),
        ),
      );

      expect(find.text(_l10n.dailyCapWarningTitle), findsOneWidget);
      // No duration is known on this generic surface: the plain limit body
      // is shown instead of "0 min selected".
      expect(find.text(_l10n.dailyLimitReachedBody), findsOneWidget);

      await tester.tap(find.text(_l10n.cancel));
      await tester.pumpAndSettle();
      await run.pending;
      expect(run.outcome, isFalse);
    });

    testWidgets('continuing anyway returns true', (tester) async {
      final run = await _run(
        tester,
        (context) => enforceStudyCapBeforeStart(
          context,
          guard: _FakeCapGuard(
            startResults: [
              Result.success(
                const StudyCapStartDecision(
                  remainingMinutes: 5,
                  capReached: true,
                ),
              ),
            ],
          ),
          plannedMinutes: 20,
        ),
      );

      expect(find.text(_l10n.dailyCapWarningBody(20, 5)), findsOneWidget);

      await tester.tap(find.text(_l10n.continueAnyway));
      await tester.pumpAndSettle();
      await run.pending;
      expect(run.outcome, isTrue);
    });

    testWidgets('a failed read asks and a retry can allow the start', (
      tester,
    ) async {
      final run = await _run(
        tester,
        (context) => enforceStudyCapBeforeStart(
          context,
          guard: _FakeCapGuard(
            startResults: [
              Result.failure('stats unavailable'),
              Result.success(StudyCapStartDecision.disabled),
            ],
          ),
        ),
      );

      expect(find.text(_l10n.somethingWentWrong), findsOneWidget);

      await tester.tap(find.text(_l10n.retry));
      await tester.pumpAndSettle();
      await run.pending;
      expect(run.outcome, isTrue);
    });
  });

  group('enforceStudyCapMidSession', () {
    testWidgets('end session returns false when the cap is exceeded', (
      tester,
    ) async {
      final run = await _run(
        tester,
        (context) => enforceStudyCapMidSession(
          context,
          guard: _FakeCapGuard(midResults: [Result.success(true)]),
          elapsed: const Duration(minutes: 31),
        ),
      );

      expect(find.text(_l10n.dailyLimitReached), findsOneWidget);

      await tester.tap(find.text(_l10n.endSession));
      await tester.pumpAndSettle();
      await run.pending;
      expect(run.outcome, isFalse);
    });

    testWidgets('tapping outside the dialog neither closes nor ends (#4141)', (
      tester,
    ) async {
      final run = await _run(
        tester,
        (context) => enforceStudyCapMidSession(
          context,
          guard: _FakeCapGuard(midResults: [Result.success(true)]),
          elapsed: const Duration(minutes: 31),
        ),
      );

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.dailyLimitReached), findsOneWidget);

      await tester.tap(find.text(_l10n.continueAnyway));
      await tester.pumpAndSettle();
      await run.pending;
      expect(run.outcome, isTrue);
    });

    testWidgets('continue anyway keeps studying', (tester) async {
      final run = await _run(
        tester,
        (context) => enforceStudyCapMidSession(
          context,
          guard: _FakeCapGuard(midResults: [Result.success(true)]),
          elapsed: const Duration(minutes: 31),
        ),
      );

      await tester.tap(find.text(_l10n.continueAnyway));
      await tester.pumpAndSettle();
      await run.pending;
      expect(run.outcome, isTrue);
    });

    testWidgets('a failed read fails closed with retry or end', (tester) async {
      final run = await _run(
        tester,
        (context) => enforceStudyCapMidSession(
          context,
          guard: _FakeCapGuard(
            midResults: [
              Result.failure('stats unavailable'),
              Result.success(false),
            ],
          ),
          elapsed: const Duration(minutes: 31),
        ),
      );

      expect(find.text(_l10n.somethingWentWrong), findsOneWidget);
      expect(find.text(_l10n.endSession), findsOneWidget);

      await tester.tap(find.text(_l10n.retry));
      await tester.pumpAndSettle();
      await run.pending;
      expect(run.outcome, isTrue);
    });
  });
}
