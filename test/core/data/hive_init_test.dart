import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/topic_model.dart';

void main() {
  test('cold and concurrent startup share every canonical typed box', () async {
    final dir = await Directory.systemTemp.createTemp();
    Hive.init(dir.path);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    await Future.wait([
      HiveInitializer.initialize(),
      HiveInitializer.initialize(),
    ]);
    final names = <String>{};
    final handles = <String, Box<dynamic>>{};
    HiveInitializer.visitBoxes(<T>(String name) {
      expect(names.add(name), isTrue);
      handles[name] = Hive.box<T>(name);
    });
    expect(names, {
      ...HiveBoxNames.allBackupBoxes,
      ...HiveBoxNames.allStudyDataBoxes,
      HiveBoxNames.studentId,
      HiveBoxNames.planContext,
      HiveBoxNames.dbVersion,
      HiveBoxNames.restoreJournal,
    });
    await HiveInitializer.initialize();
    HiveInitializer.visitBoxes(
      <T>(String name) => expect(Hive.box<T>(name), same(handles[name])),
    );
    await expectLater(
      HiveInitializer.box<dynamic>('topics'),
      throwsA(isA<HiveError>()),
    );
    expect(await HiveInitializer.box<Topic>('topics'), same(handles['topics']));
  });
}
