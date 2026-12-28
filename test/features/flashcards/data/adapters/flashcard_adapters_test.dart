import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/flashcards/data/adapters/flashcard_adapters.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import '../../../../helpers/hive_test_utils.dart';

/// Minimal [BinaryReader] replaying a field stream (field-index byte, value,
/// ...). Lets tests feed the adapters a record written before a Hive field
/// existed, without a second Hive type registry.
class _ReplayBinaryReader implements BinaryReader {
  _ReplayBinaryReader(this._values);

  final List<dynamic> _values;
  int _index = 0;

  @override
  int readByte() => _values[_index++] as int;

  @override
  dynamic read([int? typeId]) => _values[_index++];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

late String _hivePath;


TestBinaryReader _frameReader(Map<int, dynamic> fields) {
  final cache = <int, dynamic>{0: fields.length};
  var position = 1;
  fields.forEach((key, value) {
    cache[position++] = key;
    cache[position++] = value;
  });
  return TestBinaryReader(cache);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('flashcard_adapters_test_');
    _hivePath = dir.path;
    Hive.init(_hivePath);
    Hive.registerAdapter(FlashcardAdapter());
    Hive.registerAdapter(FlashcardReviewStateAdapter());
    Hive.registerAdapter(StudyGuideAdapter());
    Hive.registerAdapter(ConceptMapAdapter());
    Hive.registerAdapter(ConceptNodeAdapter());
    Hive.registerAdapter(ConceptEdgeAdapter());
  });

  tearDownAll(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    await Directory(_hivePath).delete(recursive: true);
  });

  group('FlashcardAdapter', () {
    test('typeId is 38', () => expect(FlashcardAdapter().typeId, 38));

    test('write/read round-trip', () async {
      final box = await Hive.openBox<Flashcard>('fc_rt');
      final now = DateTime(2026, 7, 23);
      final card = Flashcard(
        id: 'fc1',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        front: 'Q?',
        back: 'A',
        tags: ['tag'],
        createdAt: now,
        updatedAt: now,
        nextReview: DateTime(2026, 8, 1),
        mastery: 0.5,
        srDataJson: '{"r":2,"ef":2.6,"pi":86400000,"lr":1785000000000}',
        generatedBy: GeneratedBy.ai,
        validationStatus: ValidationStatus.approved,
        reviewStatesByStudent: {
          'student-a': '{"studentId":"student-a","mastery":1.0}',
        },
      );
      await box.put('fc1', card);
      final restored = box.get('fc1')!;
      expect(restored.id, 'fc1');
      expect(restored.front, 'Q?');
      expect(restored.tags, ['tag']);
      expect(restored.mastery, 0.5);
      expect(restored.nextReview, DateTime(2026, 8, 1));
      expect(restored.generatedBy, GeneratedBy.ai);
      expect(restored.validationStatus, ValidationStatus.approved);
      expect(
        restored.srDataJson,
        '{"r":2,"ef":2.6,"pi":86400000,"lr":1785000000000}',
      );
      expect(restored.reviewStatesByStudent, {
        'student-a': '{"studentId":"student-a","mastery":1.0}',
      });
      await box.close();
    });

    test('round-trip preserves null srDataJson', () async {
      final box = await Hive.openBox<Flashcard>('fc_rt_null');
      final now = DateTime(2026, 7, 23);
      final card = Flashcard(
        id: 'fc2',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        front: 'Q?',
        back: 'A',
        createdAt: now,
        updatedAt: now,
      );
      await box.put('fc2', card);
      final restored = box.get('fc2')!;
      expect(restored.srDataJson, isNull);
      await box.close();
    });

    test('legacy record without the new fields reads manual / pending', () {
      final now = DateTime(2026, 7, 23);
      final reader = _ReplayBinaryReader([
        12,
        0, 'fc1',
        1, 's1',
        2, 't1',
        3, 'sub1',
        4, 'Q?',
        5, 'A',
        6, <String>['tag'],
        7, now,
        8, now,
        9, null,
        10, 0.5,
        11, null,
      ]);
      final restored = FlashcardAdapter().read(reader);
      expect(restored.generatedBy, GeneratedBy.manual);
      expect(restored.validationStatus, ValidationStatus.pending);
    });
  });

  group('FlashcardReviewStateAdapter', () {
    test('typeId is 46', () => expect(FlashcardReviewStateAdapter().typeId, 46));

    test('write/read round-trip preserves every field', () async {
      final box = await Hive.openBox<FlashcardReviewState>('fcs_rt');
      final state = FlashcardReviewState(
        studentId: 'student-a',
        cardId: 'fc1',
        nextReview: DateTime(2026, 8, 1),
        mastery: 0.65,
        srDataJson: '{"r":2,"ef":2.6}',
        updatedAt: DateTime(2026, 7, 23),
      );
      await box.put(state.storageKey, state);
      final restored = box.get(state.storageKey)!;
      expect(restored.studentId, 'student-a');
      expect(restored.cardId, 'fc1');
      expect(restored.nextReview, DateTime(2026, 8, 1));
      expect(restored.mastery, 0.65);
      expect(restored.srDataJson, '{"r":2,"ef":2.6}');
      expect(restored.updatedAt, DateTime(2026, 7, 23));
      await box.close();
    });

    test('round-trip preserves a null nextReview and srDataJson', () async {
      final box = await Hive.openBox<FlashcardReviewState>('fcs_rt_null');
      final state = FlashcardReviewState(
        studentId: 'student-a',
        cardId: 'fc2',
        updatedAt: DateTime(2026, 7, 23),
      );
      await box.put(state.storageKey, state);
      final restored = box.get(state.storageKey)!;
      expect(restored.nextReview, isNull);
      expect(restored.srDataJson, isNull);
      await box.close();
    });
  });

  group('StudyGuideAdapter', () {
    test('typeId is 39', () => expect(StudyGuideAdapter().typeId, 39));

    test('round-trip preserves fields', () async {
      final box = await Hive.openBox<StudyGuide>('sg_rt');
      final now = DateTime(2026, 7, 23);
      final guide = StudyGuide(
        id: 'sg1',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        title: 'Study Guide: X',
        content: 'content',
        createdAt: now,
        generatedBy: GeneratedBy.ai,
        validationStatus: ValidationStatus.needsReview,
      );
      await box.put('sg1', guide);
      final restored = box.get('sg1')!;
      expect(restored.id, 'sg1');
      expect(restored.title, 'Study Guide: X');
      expect(restored.content, 'content');
      expect(restored.generatedBy, GeneratedBy.ai);
      expect(restored.validationStatus, ValidationStatus.needsReview);
      await box.close();
    });

    test('legacy record without the new fields reads manual / pending', () {
      final now = DateTime(2026, 7, 23);
      final reader = _ReplayBinaryReader([
        7,
        0, 'sg1',
        1, 's1',
        2, 't1',
        3, 'sub1',
        4, 'Study Guide',
        5, 'content',
        6, now,
      ]);
      final restored = StudyGuideAdapter().read(reader);
      expect(restored.generatedBy, GeneratedBy.manual);
      expect(restored.validationStatus, ValidationStatus.pending);
    });
  });

  group('ConceptMapAdapter', () {
    test('typeId is 40', () => expect(ConceptMapAdapter().typeId, 40));

    test('write/read round-trip with nodes and edges', () async {
      final box = await Hive.openBox<ConceptMap>('cm_rt');
      final now = DateTime(2026, 7, 23);
      final map = ConceptMap(
        id: 'cm1',
        sourceId: 's1',
        topicId: 't1',
        subjectId: 'sub1',
        title: 'Concept Map: X',
        nodes: [
          ConceptNode(id: 'n1', label: 'A', description: 'desc'),
          ConceptNode(id: 'n2', label: 'B'),
        ],
        edges: [ConceptEdge(fromId: 'n1', toId: 'n2', relationship: 'rel')],
        createdAt: now,
        generatedBy: GeneratedBy.ai,
        validationStatus: ValidationStatus.approved,
      );
      await box.put('cm1', map);
      final restored = box.get('cm1')!;
      expect(restored.id, 'cm1');
      expect(restored.nodes.length, 2);
      expect(restored.nodes[0].label, 'A');
      expect(restored.edges.length, 1);
      expect(restored.edges[0].relationship, 'rel');
      expect(restored.generatedBy, GeneratedBy.ai);
      expect(restored.validationStatus, ValidationStatus.approved);
      await box.close();
    });

    test('legacy record without the new fields reads manual / pending', () {
      final now = DateTime(2026, 7, 23);
      final reader = _ReplayBinaryReader([
        8,
        0, 'cm1',
        1, 's1',
        2, 't1',
        3, 'sub1',
        4, 'Concept Map',
        5, <ConceptNode>[],
        6, <ConceptEdge>[],
        7, now,
      ]);
      final restored = ConceptMapAdapter().read(reader);
      expect(restored.generatedBy, GeneratedBy.manual);
      expect(restored.validationStatus, ValidationStatus.pending);
    });
  });

  group('ConceptNodeAdapter', () {
    test('typeId is 41', () => expect(ConceptNodeAdapter().typeId, 41));

    test('write/read round-trip', () async {
      final box = await Hive.openBox<ConceptNode>('cn_rt');
      final node = ConceptNode(id: 'n1', label: 'A', description: 'd');
      await box.put('n1', node);
      final restored = box.get('n1')!;
      expect(restored.id, 'n1');
      expect(restored.label, 'A');
      expect(restored.description, 'd');
      await box.close();
    });
  });

  group('ConceptEdgeAdapter', () {
    test('typeId is 42', () => expect(ConceptEdgeAdapter().typeId, 42));

    test('write/read round-trip', () async {
      final box = await Hive.openBox<ConceptEdge>('ce_rt');
      final edge = ConceptEdge(fromId: 'n1', toId: 'n2', relationship: 'rel');
      await box.put('ce1', edge);
      final restored = box.get('ce1')!;
      expect(restored.fromId, 'n1');
      expect(restored.toId, 'n2');
      expect(restored.relationship, 'rel');
      await box.close();
    });
  });

  group('malformed frames (#2820)', () {
    test('mixed-type Flashcard tags are filtered at read', () {
      final now = DateTime(2026, 1, 1);
      final restored = FlashcardAdapter().read(_frameReader({
        0: 'fc1',
        1: 's1',
        2: 't1',
        3: 'sub1',
        4: 'Q?',
        5: 'A',
        6: ['tag1', 7, 'tag2'],
        7: now,
        8: now,
      }));
      expect(restored.tags, ['tag1', 'tag2']);
    });

    test('mixed-type ConceptMap nodes/edges are filtered at read', () {
      final now = DateTime(2026, 1, 1);
      final restored = ConceptMapAdapter().read(_frameReader({
        0: 'cm1',
        1: 's1',
        2: 't1',
        3: 'sub1',
        4: 'Map',
        5: [ConceptNode(id: 'n1', label: 'One'), 'bad'],
        6: [ConceptEdge(fromId: 'n1', toId: 'n1', relationship: 'self'), 42],
        7: now,
      }));
      expect(restored.nodes.map((n) => n.id), ['n1']);
      expect(restored.edges.single.relationship, 'self');
    });
  });
}
