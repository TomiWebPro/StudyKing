import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';

import 'mentor_screen_test_helpers.dart';

/// Session repo that reports one completed late-night session for any date,
/// so the wellbeing check produces a late-night nudge on top of the revision
/// nudge triggered by at-risk questions.
class _LateNightSessionRepo extends FakeSessionRepo {
  @override
  Future<Result<List<Session>>> getByDate(
    String studentId,
    DateTime date,
  ) async {
    final now = DateTime.now();
    return Result.success([
      Session(
        id: 'late-1',
        studentId: studentId,
        startTime: DateTime(now.year, now.month, now.day, 23, 0),
        endTime: DateTime(now.year, now.month, now.day, 23, 30),
        actualDurationMs: 1800000,
        completed: true,
        status: SessionStatus.completed,
      ),
    ]);
  }
}

List<ChatBubble> _nudgeBubbles(WidgetTester tester) => tester
    .widgetList<ChatBubble>(find.byType(ChatBubble))
    .where((bubble) => bubble.message.id.startsWith('nudge_'))
    .toList();

void main() {
  // Issue #1942 (class ad-hoc-entity-ids): every nudge produced by one turn
  // used to share a millisecond id, so the message list held duplicate
  // ValueKeys. Converged on IdGenerator, each message id is unique.
  testWidgets('two nudges from one turn get distinct message ids and keys',
      (tester) async {
    final mastery = FakeMasteryGraphService();
    final now = DateTime.now();
    mastery.setAtRiskQuestions(List.generate(
      3,
      (i) => QuestionMasteryState(
        studentId: 'test-student',
        questionId: 'q-$i',
        lastAttempt: now,
        nextReview: now,
      ),
    ));

    await tester.pumpWidget(buildMentorTestApp(
      masteryGraph: mastery,
      sessionRepository: _LateNightSessionRepo(),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Hello mentor');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));

    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (_nudgeBubbles(tester).length >= 2) break;
    }

    final nudgeBubbles = _nudgeBubbles(tester);
    expect(nudgeBubbles, hasLength(2));
    expect(
      nudgeBubbles.map((bubble) => bubble.message.id).toSet(),
      hasLength(2),
    );
    // The list keys are the persisted nudge ids, not wall-clock ids: the
    // late-night nudge persists as `wellbeing_…` and the revision nudge as
    // `revision_…`.
    expect(
      nudgeBubbles.any((b) => b.message.id.startsWith('nudge_wellbeing_')),
      isTrue,
    );
    expect(
      nudgeBubbles.any((b) => b.message.id.startsWith('nudge_revision_')),
      isTrue,
    );
    expect(tester.takeException(), isNull);

    // Drain any pending timers (throttle, debounce) before the test ends.
    await tester.pump(const Duration(seconds: 3));
  });
}
