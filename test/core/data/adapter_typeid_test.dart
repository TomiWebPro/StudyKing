import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_type_ids.dart';
import 'package:studyking/features/teaching/data/adapters/lesson_recap_adapter.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

class _OldRecap extends LessonRecapAdapter {
  @override
  int get typeId => 30;
}

void main() {
  test('production adapters have distinct IDs', () {
    final ids = <int>[];
    visitHiveAdapters(<T>(TypeAdapter<T> adapter) => ids.add(adapter.typeId));
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids, containsAll([30, 45]));
  });
  test('old type 30 recaps are rewritten with ID 45', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() async {
      await Hive.close();
      Hive.resetAdapters();
      await dir.delete(recursive: true);
    });
    Hive.init(dir.path);
    Hive.registerAdapter(_OldRecap());
    final box = await Hive.openBox<LessonRecapModel>('lesson_recaps');
    await box.put(
      'id',
      LessonRecapModel.fromJson({
        'id': 'id',
        'sessionId': 's',
        'studentId': 'st',
        'subjectId': 'su',
        'topicId': 't',
        'topicTitle': 'title',
        'generatedAt': DateTime.now().toIso8601String(),
      }),
    );
    await Hive.close();
    Hive.resetAdapters();
    await HiveInitializer.initialize();
    await Hive.close();
    Hive.resetAdapters();
    Hive.registerAdapter(LessonRecapAdapter());
    expect(
      (await HiveInitializer.box<LessonRecapModel>(
        'lesson_recaps',
      )).get('id')?.topicTitle,
      'title',
    );
  });
}
