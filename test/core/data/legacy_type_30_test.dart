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
}
