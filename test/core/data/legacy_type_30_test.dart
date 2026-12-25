import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_type_ids.dart';
import 'package:studyking/core/data/legacy_type_30.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_metric_model.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

class _Reader extends Fake implements BinaryReader {
  final Iterator<Object?> values;
  _Reader(List<Object?> frame) : values = frame.iterator;

  @override
  int readByte() => read() as int;

  @override
  dynamic read([int? typeId]) {
    expect(values.moveNext(), isTrue);
    return values.current;
  }
}

class _Writer extends Fake implements BinaryWriter {
  final frame = <Object?>[];

  @override
  void writeByte(int byte) => frame.add(byte);

  @override
  void write<T>(T value, {bool writeTypeId = true}) => frame.add(value);
}

/// Hand-written stand-in proving [LegacyType30] is a marker interface:
/// an arbitrary class can implement it without providing any members.
class _FakeLegacyType30 implements LegacyType30 {
  const _FakeLegacyType30(this.label);

  final String label;
}

PlanAdherenceMetric _metric() => PlanAdherenceMetric(
  date: DateTime.utc(2026, 12, 15),
  studentId: 'student-1',
  plannedQuestions: 10,
  actualQuestions: 8,
  plannedMinutes: 60,
  actualMinutes: 45,
  adherenceScore: 0.8,
);

void main() {
  // Exercise the registered adapter, including its legacy discriminator (#1020).
  late TypeAdapter<LegacyType30> adapter;
  setUp(() {
    visitHiveAdapters(<T>(entry) {
      if (entry.typeId == 30) adapter = entry as TypeAdapter<LegacyType30>;
    });
  });

  test('a string ID in field zero identifies a legacy lesson recap', () {
    final recap = adapter.read(_Reader([
      7, 0, 'recap', 1, 'session', 3, 'student', 4, 'math',
      5, 'topic', 6, 'Fractions', 10, 'Summary',
    ])) as LessonRecapModel;
    expect(recap.id, 'recap');
    expect(recap.topicTitle, 'Fractions');
    expect(recap.summary, 'Summary');
  });

  test('a date identifies a metric and the complete frame round-trips', () {
    final date = DateTime.utc(2025, 6, 3);
    final frame = <Object?>[
      8, 0, date, 1, 'student', 2, 10, 3, 7, 4, 60, 5, 42,
      6, 0.7, 7, {'source': 'legacy'},
    ];
    final metric = adapter.read(_Reader(frame)) as PlanAdherenceMetric;
    expect(metric.date, date);
    expect(metric.studentId, 'student');
    final writer = _Writer();
    adapter.write(writer, metric);
    expect(writer.frame, frame);
    final copy = adapter.read(_Reader(writer.frame)) as PlanAdherenceMetric;
    expect(copy.actualMinutes, 42);
    expect(copy.adherenceScore, 0.7);
    expect(copy.metadata, {'source': 'legacy'});
  });

  group('LegacyType30', () {
    test('real metric model is a LegacyType30 through the interface', () {
      final metric = _metric();

      final LegacyType30 legacy = metric;

      expect(legacy, isA<LegacyType30>());
      expect(legacy, isA<PlanAdherenceMetric>());
      // Assigning through the marker interface preserves identity, which is
      // what the type-30 Hive adapter relies on when it casts values back.
      expect(identical(legacy, metric), isTrue);
      expect((legacy as PlanAdherenceMetric).studentId, 'student-1');
    });

    test('metric survives a round-trip through a LegacyType30 collection', () {
      final metric = _metric();
      final values = <LegacyType30>[_metric(), const _FakeLegacyType30('x')];

      expect(values.whereType<PlanAdherenceMetric>(), hasLength(1));
      expect(values.whereType<_FakeLegacyType30>().single.label, 'x');
      expect(values, contains(metric));
    });

    test('marker interface can be implemented by a standalone class', () {
      const fake = _FakeLegacyType30('stand-in');

      const LegacyType30 legacy = fake;

      expect(legacy, isA<_FakeLegacyType30>());
      expect((legacy as _FakeLegacyType30).label, 'stand-in');
      expect(fake == const _FakeLegacyType30('stand-in'), isTrue);
    });
  });
}
