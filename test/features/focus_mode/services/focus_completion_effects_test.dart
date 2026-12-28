import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/focus_mode/services/focus_completion_effects.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';

class _FakeSessionRepository extends SessionRepository {
  @override
  Future<Result<void>> save(String key, Session session) async =>
      Result.success(null);
}

/// Timer service stand-in that lets the test emit completion notifications
/// exactly like the real service's callback list does.
class _FakeStudyTimerService extends StudyTimerService {
  _FakeStudyTimerService() : super(repository: _FakeSessionRepository());

  final List<void Function(Session)> callbacks = [];

  @override
  void addOnSessionComplete(void Function(Session) callback) {
    callbacks.add(callback);
  }

  @override
  void removeOnSessionComplete(void Function(Session) callback) {
    callbacks.remove(callback);
  }

  void emit(Session session) {
    for (final callback in List.of(callbacks)) {
      callback(session);
    }
  }
}

Session _session(String id) => Session(
      id: id,
      studentId: 'student-1',
      type: SessionType.focus,
      startTime: DateTime(2026, 5, 19, 10),
      endTime: DateTime(2026, 5, 19, 10, 25),
      plannedDurationMinutes: 25,
      actualDurationMs: 1500000,
      completed: true,
    );

void main() {
  group('FocusCompletionEffects', () {
    test('records adherence and checks badges once per completed session',
        () async {
      final timer = _FakeStudyTimerService();
      final recorded = <String>[];
      var badgeChecks = 0;
      final effects = FocusCompletionEffects(
        addOnSessionComplete: timer.addOnSessionComplete,
        removeOnSessionComplete: timer.removeOnSessionComplete,
        recordAdherence: (session) async => recorded.add(session.id),
        checkBadges: () async => badgeChecks++,
      );

      timer.emit(_session('s1'));
      await Future<void>.delayed(Duration.zero);

      expect(recorded, ['s1']);
      expect(badgeChecks, 1);

      // A duplicate notification for the same session must not re-record.
      timer.emit(_session('s1'));
      await Future<void>.delayed(Duration.zero);

      expect(recorded, ['s1']);
      expect(badgeChecks, 1);

      effects.dispose();
    });

    test('a failing adherence record does not stop the badge check', () async {
      final timer = _FakeStudyTimerService();
      var badgeChecks = 0;
      final effects = FocusCompletionEffects(
        addOnSessionComplete: timer.addOnSessionComplete,
        removeOnSessionComplete: timer.removeOnSessionComplete,
        recordAdherence: (_) async => throw Exception('adherence failed'),
        checkBadges: () async => badgeChecks++,
      );

      timer.emit(_session('s2'));
      await Future<void>.delayed(Duration.zero);

      expect(badgeChecks, 1);
      effects.dispose();
    });

    test('dispose removes the listener from the timer service', () async {
      final timer = _FakeStudyTimerService();
      var badgeChecks = 0;
      final effects = FocusCompletionEffects(
        addOnSessionComplete: timer.addOnSessionComplete,
        removeOnSessionComplete: timer.removeOnSessionComplete,
        recordAdherence: (_) async {},
        checkBadges: () async => badgeChecks++,
      );

      expect(timer.callbacks, hasLength(1));
      effects.dispose();
      expect(timer.callbacks, isEmpty);

      timer.emit(_session('s3'));
      await Future<void>.delayed(Duration.zero);
      expect(badgeChecks, 0);
    });
  });
}
