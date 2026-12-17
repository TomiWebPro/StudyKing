import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/flashcards/data/adapters/flashcard_adapters.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';

late String _hivePath;
int _counter = 0;

ConceptMap _map(String id, String sourceId, String topicId) => ConceptMap(
      id: id,
      sourceId: sourceId,
      topicId: topicId,
      subjectId: 'sub1',
      title: 'Concept Map: $id',
      nodes: [ConceptNode(id: 'n1', label: 'A')],
      edges: [],
      createdAt: DateTime(2026, 7, 23),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('cm_repo_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(ConceptMapAdapter());
    Hive.registerAdapter(ConceptNodeAdapter());
    Hive.registerAdapter(ConceptEdgeAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('happy path', () {
    late ConceptMapRepository repo;
    late Box<ConceptMap> box;

    setUp(() async {
      _counter++;
      box = await Hive.openBox<ConceptMap>('cm_box_$_counter');
      repo = ConceptMapRepository();
      repo.attachBox(box);
    });

    tearDown(() async {
      await box.close();
      await Hive.deleteBoxFromDisk('cm_box_$_counter');
    });

    test('create stores a concept map', () async {
      final result = await repo.create(_map('cm1', 's1', 't1'));
      expect(result.isSuccess, isTrue);
      final all = (await repo.getAll()).data ?? [];
      expect(all.length, 1);
    });

    test('getBySource filters by sourceId', () async {
      await repo.create(_map('cm1', 's1', 't1'));
      await repo.create(_map('cm2', 's2', 't1'));
      final result = await repo.getBySource('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.length, 1);
      expect(result.data!.first.sourceId, 's1');
    });

    test('getByTopic filters by topicId', () async {
      await repo.create(_map('cm1', 's1', 't1'));
      await repo.create(_map('cm2', 's1', 't2'));
      final result = await repo.getByTopic('t2');
      expect(result.isSuccess, isTrue);
      expect(result.data!.length, 1);
      expect(result.data!.first.topicId, 't2');
    });

    test('getBySource returns empty when no match', () async {
      await repo.create(_map('cm1', 's1', 't1'));
      final result = await repo.getBySource('missing');
      expect(result.isSuccess, isTrue);
      expect(result.data!, isEmpty);
    });

    test('deleteBySource removes only that source\'s maps', () async {
      await repo.create(_map('cm1', 's1', 't1'));
      await repo.create(_map('cm2', 's1', 't1'));
      await repo.create(_map('cm3', 's2', 't1'));

      final result = await repo.deleteBySource('s1');

      expect(result.isSuccess, isTrue);
      expect(result.data, 2);
      expect((await repo.getAll()).data!.single.id, 'cm3');
    });

    test('deleteByTopic removes only that topic\'s maps', () async {
      await repo.create(_map('cm1', 's1', 't1'));
      await repo.create(_map('cm2', 's1', 't2'));

      final result = await repo.deleteByTopic('t1');

      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
      expect((await repo.getAll()).data!.single.id, 'cm2');
    });
  });

  group('init', () {
    test('init opens the conceptMaps box', () async {
      final repo = ConceptMapRepository();
      if (Hive.isBoxOpen(HiveBoxNames.conceptMaps)) {
        await Hive.box(HiveBoxNames.conceptMaps).close();
        await Hive.deleteBoxFromDisk(HiveBoxNames.conceptMaps);
      }
      final result = await repo.init();
      expect(result.isSuccess, isTrue);
      expect(repo.isOpen, isTrue);
    });

    test('init logs a warning and fails when the box was opened with a different type', () async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = original);

      if (Hive.isBoxOpen(HiveBoxNames.conceptMaps)) {
        await Hive.box<ConceptMap>(HiveBoxNames.conceptMaps).close();
        await Hive.deleteBoxFromDisk(HiveBoxNames.conceptMaps);
      }
      // Open as dynamic to force the type-mismatch path in init: strict
      // policy — init fails and the existing handle is left untouched.
      await Hive.openBox(HiveBoxNames.conceptMaps);
      try {
        final repo = ConceptMapRepository();
        final result = await repo.init();

        expect(result.isFailure, isTrue);
        expect(
          logs.where((l) => l.contains('[W]') && l.contains(HiveBoxNames.conceptMaps)),
          isNotEmpty,
        );
      } finally {
        if (Hive.isBoxOpen(HiveBoxNames.conceptMaps)) {
          await Hive.box(HiveBoxNames.conceptMaps).close();
        }
        await Hive.deleteBoxFromDisk(HiveBoxNames.conceptMaps);
      }
    });
  });

  group('failure paths', () {
    test('getBySource without open box returns failure', () async {
      await Hive.close();
      final repo = ConceptMapRepository();
      final result = await repo.getBySource('s1');
      expect(result.isFailure, isTrue);
    });
  });
}
