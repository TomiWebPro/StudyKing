import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/mentor/services/syllabus_focus_service.dart';

/// Hand-written mutable clock (no mockito/mocktail) — AGENTS.md.
class FakeClock implements Clock {
  DateTime _now;
  FakeClock(this._now);

  @override
  DateTime now() => _now;

  void advance(Duration duration) => _now = _now.add(duration);
}

/// Hand-written in-memory focus store (no mockito/mocktail) — AGENTS.md.
class FakeSyllabusFocusStore implements SyllabusFocusStore {
  Map<String, dynamic>? saved;
  bool failWrites = false;
  int clears = 0;

  @override
  Map<String, dynamic>? read() => saved;

  @override
  Future<bool> write(Map<String, dynamic> value) async {
    if (failWrites) return false;
    saved = value;
    return true;
  }

  @override
  Future<bool> clear() async {
    clears++;
    saved = null;
    return true;
  }
}

void main() {
  test(
    'changing focus replaces the title and duration of the prior subject',
    () {
      final service = SyllabusFocusService();
      expect(service.hasFocus, isFalse);
      service.setFocus('math', subjectTitle: 'Math', days: 14);
      expect(service.hasFocus, isTrue);
      expect(service.subjectTitle, 'Math');
      expect(service.days, 14);

      service.setFocus('history');
      expect(service.subjectId, 'history');
      expect(service.subjectTitle, isNull);
      expect(service.days, isNull);
    },
  );

  test(
    'empty subject preserves the current focus until explicitly cleared',
    () {
      final service = SyllabusFocusService()
        ..setFocus('math', subjectTitle: 'Math', days: 7)
        ..setFocus('', subjectTitle: 'Invalid', days: 1);
      expect(service.subjectId, 'math');
      expect(service.subjectTitle, 'Math');
      expect(service.days, 7);

      service.clearFocus();
      expect(service.hasFocus, isFalse);
      expect(service.subjectId, isNull);
      expect(service.subjectTitle, isNull);
      expect(service.days, isNull);
    },
  );

  // #1048: a focus set "for N days" must stop applying after N days.
  test('focus expires after its days and is treated as cleared', () {
    final start = DateTime(2026, 9, 1, 9);
    final clock = FakeClock(start);
    final service = SyllabusFocusService(clock: clock)
      ..setFocus('math', subjectTitle: 'Math AA HL', days: 14);

    expect(service.hasFocus, isTrue);
    expect(service.days, 14);
    expect(service.expiresAt, start.add(const Duration(days: 14)));

    clock.advance(const Duration(days: 13));
    expect(service.hasFocus, isTrue);
    expect(service.subjectId, 'math');

    clock.advance(const Duration(days: 1, seconds: 1));
    expect(service.hasFocus, isFalse);
    expect(service.subjectId, isNull);
    expect(service.subjectTitle, isNull);
    expect(service.days, isNull);
    expect(service.expiresAt, isNull);
  });

  test('focus is expired at the exact expiry instant', () {
    final start = DateTime(2026, 9, 1, 9);
    final clock = FakeClock(start);
    final service = SyllabusFocusService(clock: clock)
      ..setFocus('math', days: 2);

    clock.advance(const Duration(days: 2));
    expect(service.hasFocus, isFalse);
  });

  test('indefinite focus (no days) never expires', () {
    final clock = FakeClock(DateTime(2026, 9, 1));
    final service = SyllabusFocusService(clock: clock)
      ..setFocus('math', subjectTitle: 'Math');

    clock.advance(const Duration(days: 3650));
    expect(service.hasFocus, isTrue);
    expect(service.subjectId, 'math');
    expect(service.days, isNull);
    expect(service.expiresAt, isNull);
  });

  test('days above the maximum are clamped with a matching expiry', () {
    final start = DateTime(2026, 9, 1, 9);
    final clock = FakeClock(start);
    final service = SyllabusFocusService(clock: clock)
      ..setFocus('math', days: 100000);

    expect(service.days, SyllabusFocusService.maxFocusDays);
    expect(
      service.expiresAt,
      start.add(Duration(days: SyllabusFocusService.maxFocusDays)),
    );
    expect(service.hasFocus, isTrue);

    clock.advance(Duration(days: SyllabusFocusService.maxFocusDays + 1));
    expect(service.hasFocus, isFalse);
  });

  test('a new focus can be set after the previous one expires', () {
    final clock = FakeClock(DateTime(2026, 9, 1));
    final service = SyllabusFocusService(clock: clock)
      ..setFocus('math', days: 1);

    clock.advance(const Duration(days: 2));
    expect(service.hasFocus, isFalse);

    service.setFocus('history', subjectTitle: 'History');
    expect(service.hasFocus, isTrue);
    expect(service.subjectId, 'history');
    expect(service.expiresAt, isNull);
  });

  // #4054: a focus set "for the next 2 weeks" must survive a restart.
  test('focus persists and hydrates into a new service instance', () async {
    final store = FakeSyllabusFocusStore();
    final start = DateTime(2026, 9, 1, 9);
    SyllabusFocusService(clock: FakeClock(start), store: store)
        .setFocus('math-hl', subjectTitle: 'Math AA HL', days: 14);
    await pumpEventQueue();

    expect(store.saved, isNotNull);
    final restarted = SyllabusFocusService(
      clock: FakeClock(start.add(const Duration(days: 1))),
      store: store,
    );
    expect(restarted.subjectId, 'math-hl');
    expect(restarted.subjectTitle, 'Math AA HL');
    expect(restarted.days, 14);
    expect(restarted.expiresAt, start.add(const Duration(days: 14)));
    expect(restarted.hasFocus, isTrue);
  });

  test('an expired persisted focus still clears on read', () async {
    final store = FakeSyllabusFocusStore()
      ..saved = {
        'subjectId': 'math',
        'days': 2,
        'expiresAt': DateTime(2026, 9, 3).toIso8601String(),
      };
    final service = SyllabusFocusService(
      clock: FakeClock(DateTime(2026, 9, 10)),
      store: store,
    );

    expect(service.hasFocus, isFalse);
    expect(service.subjectId, isNull);
    expect(service.expiresAt, isNull);
    await pumpEventQueue();
    expect(store.saved, isNull);
  });

  test('clearFocus clears the persisted record', () async {
    final store = FakeSyllabusFocusStore();
    final service = SyllabusFocusService(store: store);
    service.setFocus('math', days: 7);
    await pumpEventQueue();
    expect(store.saved, isNotNull);

    service.clearFocus();
    await pumpEventQueue();
    expect(store.saved, isNull);

    final restarted = SyllabusFocusService(store: store);
    expect(restarted.hasFocus, isFalse);
  });

  test('a malformed persisted record is ignored, not applied', () async {
    final store = FakeSyllabusFocusStore()
      ..saved = {'subjectId': 42, 'days': 'two weeks'};
    final service = SyllabusFocusService(store: store);

    expect(service.hasFocus, isFalse);
    expect(service.subjectId, isNull);
    expect(service.days, isNull);
  });

  test('a failed write keeps the in-memory focus for the session', () async {
    final store = FakeSyllabusFocusStore()..failWrites = true;
    final clock = FakeClock(DateTime(2026, 9, 1));
    final service = SyllabusFocusService(clock: clock, store: store)
      ..setFocus('math', days: 2);
    await pumpEventQueue();

    expect(store.saved, isNull);
    expect(service.hasFocus, isTrue);
    expect(service.expiresAt, DateTime(2026, 9, 3));
  });
}
