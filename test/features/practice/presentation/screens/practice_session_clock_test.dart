import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../shared_test_helpers.dart';
import 'package:studyking/core/utils/study_utils.dart';

final _l10n = AppLocalizationsEn();

class _MutableClock implements Clock {
  DateTime _now;
  _MutableClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration d) => _now = _now.add(d);
}

class _CapturingPlanOrchestrator extends PlanAdherenceOrchestrator {
  final List<int> recordedMinutes = [];

  @override
  Future<Result<void>> recordActivity({
    required String studentId,
    required int actualMinutes,
    int actualQuestions = 0,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async {
    recordedMinutes.add(actualMinutes);
    return Result.success(null);
  }
}

void main() {
  testWidgets(
      'saved session duration and adherence minutes follow the injected clock',
      (tester) async {
    final clock = _MutableClock(DateTime(2026, 1, 1, 12));
    final sessionRepo = FakeSessionRepository();
    final orchestrator = _CapturingPlanOrchestrator();

    await tester.pumpWidget(sessionApp(
      result: Result.success([
        question(
          id: 'q1',
          text: 'Q1',
          type: QuestionType.typedAnswer,
          markschemeText: 'a',
        ),
      ]),
      sessionRepo: sessionRepo,
      planOrchestrator: orchestrator,
      clock: clock,
    ));
    await tester.tap(find.text('Open Session'));
    await tester.pumpAndSettle();

    clock.advance(const Duration(minutes: 5));

    await tester.enterText(find.byType(TextField).first, 'a');
    await tester.pump();
    await tester.ensureVisible(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.submitAnswer));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(_l10n.next));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_l10n.next));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(sessionRepo.sessions, hasLength(1));
    expect(
      sessionRepo.sessions.single.actualDurationMs,
      const Duration(minutes: 5).inMilliseconds,
      reason: 'session duration must come from the injected clock',
    );
    expect(
      orchestrator.recordedMinutes,
      [5],
      reason: 'adherence minutes must come from the injected clock',
    );
  });
}
