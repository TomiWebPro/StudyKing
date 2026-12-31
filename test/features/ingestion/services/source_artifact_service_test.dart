import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/flashcards/data/models/concept_map_model.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/models/study_guide_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/ingestion/services/source_artifact_service.dart';

final _now = DateTime(2026, 12, 17);

Flashcard _card(String id, {String sourceId = 's1', String topicId = 't1'}) =>
    Flashcard(
      id: id,
      sourceId: sourceId,
      topicId: topicId,
      subjectId: 'sub1',
      front: 'Q $id',
      back: 'A $id',
      createdAt: _now,
      updatedAt: _now,
    );

StudyGuide _guide(String id, {String sourceId = 's1', String topicId = 't1'}) =>
    StudyGuide(
      id: id,
      sourceId: sourceId,
      topicId: topicId,
      subjectId: 'sub1',
      title: 'Guide $id',
      content: 'content $id',
      createdAt: _now,
    );

ConceptMap _map(String id, {String sourceId = 's1', String topicId = 't1'}) =>
    ConceptMap(
      id: id,
      sourceId: sourceId,
      topicId: topicId,
      subjectId: 'sub1',
      title: 'Map $id',
      nodes: [ConceptNode(id: 'n1', label: 'A')],
      edges: [],
      createdAt: _now,
    );

class _FakeLessonRepo extends LessonRepository {
  final Map<String, Lesson> rows = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Lesson?>> get(String key) async => Result.success(rows[key]);

  @override
  Future<Result<void>> create(Lesson lesson) async {
    rows[lesson.id] = lesson;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    rows.remove(key);
    return Result.success(null);
  }
}

class _FakeFlashcardRepo extends FlashcardRepository {
  final Map<String, Flashcard> cards = {};
  bool failReads = false;
  bool failDeletes = false;
  bool failCreates = false;
  int deleteBySourceCalls = 0;
  int deleteByTopicCalls = 0;

  @override
  Future<Result<void>> create(Flashcard flashcard) async {
    if (failCreates) return Result.failure('flashcard create failed');
    cards[flashcard.id] = flashcard;
    return Result.success(null);
  }

  @override
  Future<Result<List<Flashcard>>> getBySource(String sourceId) async {
    if (failReads) return Result.failure('flashcard read failed');
    return Result.success(
        cards.values.where((c) => c.sourceId == sourceId).toList());
  }

  @override
  Future<Result<int>> deleteBySource(String sourceId) async {
    deleteBySourceCalls++;
    if (failDeletes) return Result.failure('flashcard delete failed');
    final doomed = cards.values.where((c) => c.sourceId == sourceId).toList();
    for (final card in doomed) {
      cards.remove(card.id);
    }
    return Result.success(doomed.length);
  }

  @override
  Future<Result<int>> deleteByTopic(String topicId) async {
    deleteByTopicCalls++;
    if (failDeletes) return Result.failure('flashcard delete failed');
    final doomed = cards.values.where((c) => c.topicId == topicId).toList();
    for (final card in doomed) {
      cards.remove(card.id);
    }
    return Result.success(doomed.length);
  }
}

class _FakeStudyGuideRepo extends StudyGuideRepository {
  final Map<String, StudyGuide> guides = {};
  bool failReads = false;
  bool failDeletes = false;
  bool failCreates = false;
  int deleteBySourceCalls = 0;
  int deleteByTopicCalls = 0;

  @override
  Future<Result<void>> create(StudyGuide guide) async {
    if (failCreates) return Result.failure('guide create failed');
    guides[guide.id] = guide;
    return Result.success(null);
  }

  @override
  Future<Result<List<StudyGuide>>> getBySource(String sourceId) async {
    if (failReads) return Result.failure('guide read failed');
    return Result.success(
        guides.values.where((g) => g.sourceId == sourceId).toList());
  }

  @override
  Future<Result<int>> deleteBySource(String sourceId) async {
    deleteBySourceCalls++;
    if (failDeletes) return Result.failure('guide delete failed');
    final doomed = guides.values.where((g) => g.sourceId == sourceId).toList();
    for (final guide in doomed) {
      guides.remove(guide.id);
    }
    return Result.success(doomed.length);
  }

  @override
  Future<Result<int>> deleteByTopic(String topicId) async {
    deleteByTopicCalls++;
    if (failDeletes) return Result.failure('guide delete failed');
    final doomed = guides.values.where((g) => g.topicId == topicId).toList();
    for (final guide in doomed) {
      guides.remove(guide.id);
    }
    return Result.success(doomed.length);
  }
}

class _FakeConceptMapRepo extends ConceptMapRepository {
  final Map<String, ConceptMap> maps = {};
  bool failReads = false;
  bool failDeletes = false;
  bool failCreates = false;
  int deleteBySourceCalls = 0;
  int deleteByTopicCalls = 0;

  @override
  Future<Result<void>> create(ConceptMap map) async {
    if (failCreates) return Result.failure('map create failed');
    maps[map.id] = map;
    return Result.success(null);
  }

  @override
  Future<Result<List<ConceptMap>>> getBySource(String sourceId) async {
    if (failReads) return Result.failure('map read failed');
    return Result.success(
        maps.values.where((m) => m.sourceId == sourceId).toList());
  }

  @override
  Future<Result<int>> deleteBySource(String sourceId) async {
    deleteBySourceCalls++;
    if (failDeletes) return Result.failure('map delete failed');
    final doomed = maps.values.where((m) => m.sourceId == sourceId).toList();
    for (final map in doomed) {
      maps.remove(map.id);
    }
    return Result.success(doomed.length);
  }

  @override
  Future<Result<int>> deleteByTopic(String topicId) async {
    deleteByTopicCalls++;
    if (failDeletes) return Result.failure('map delete failed');
    final doomed = maps.values.where((m) => m.topicId == topicId).toList();
    for (final map in doomed) {
      maps.remove(map.id);
    }
    return Result.success(doomed.length);
  }
}

void main() {
  late _FakeFlashcardRepo cardRepo;
  late _FakeStudyGuideRepo guideRepo;
  late _FakeConceptMapRepo mapRepo;
  late SourceArtifactService service;

  setUp(() {
    cardRepo = _FakeFlashcardRepo();
    guideRepo = _FakeStudyGuideRepo();
    mapRepo = _FakeConceptMapRepo();
    service = SourceArtifactService(
      flashcardRepo: cardRepo,
      studyGuideRepo: guideRepo,
      conceptMapRepo: mapRepo,
    );
    cardRepo.cards.addAll({
      'fc1': _card('fc1'),
      'fc2': _card('fc2'),
      'fc-other': _card('fc-other', sourceId: 's2'),
    });
    guideRepo.guides.addAll({
      'sg1': _guide('sg1'),
      'sg-other': _guide('sg-other', sourceId: 's2'),
    });
    mapRepo.maps.addAll({
      'cm1': _map('cm1'),
      'cm-other': _map('cm-other', sourceId: 's2'),
    });
  });

  group('snapshotForSource', () {
    test('captures every artifact attached to the source', () async {
      final result = await service.snapshotForSource('s1');

      expect(result.isSuccess, isTrue);
      final artifacts = result.data!;
      expect(artifacts.flashcards.map((c) => c.id), ['fc1', 'fc2']);
      expect(artifacts.studyGuides.map((g) => g.id), ['sg1']);
      expect(artifacts.conceptMaps.map((m) => m.id), ['cm1']);
      expect(artifacts.isEmpty, isFalse);
    });

    test('returns an empty snapshot when nothing was generated', () async {
      final result = await service.snapshotForSource('missing');
      expect(result.isSuccess, isTrue);
      expect(result.data!.isEmpty, isTrue);
    });

    test('propagates a flashcard read failure', () async {
      cardRepo.failReads = true;
      final result = await service.snapshotForSource('s1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('flashcard read failed'));
    });

    test('propagates a study guide read failure', () async {
      guideRepo.failReads = true;
      final result = await service.snapshotForSource('s1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('guide read failed'));
    });

    test('propagates a concept map read failure', () async {
      mapRepo.failReads = true;
      final result = await service.snapshotForSource('s1');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('map read failed'));
    });
  });

  group('deleteForSource', () {
    test('removes the source artifacts from every repository', () async {
      final result = await service.deleteForSource('s1');

      expect(result.isSuccess, isTrue);
      expect(cardRepo.cards.keys, ['fc-other']);
      expect(guideRepo.guides.keys, ['sg-other']);
      expect(mapRepo.maps.keys, ['cm-other']);
    });

    test('stops at the first repository failure', () async {
      cardRepo.failDeletes = true;

      final result = await service.deleteForSource('s1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('flashcard delete failed'));
      expect(guideRepo.deleteBySourceCalls, 0,
          reason: 'later stores must not run after the cascade failed');
      expect(mapRepo.deleteBySourceCalls, 0);
    });
  });

  group('deleteForTopic', () {
    test('removes the topic artifacts from every repository', () async {
      final result = await service.deleteForTopic('t1');

      expect(result.isSuccess, isTrue);
      expect(cardRepo.deleteByTopicCalls, 1);
      expect(guideRepo.deleteByTopicCalls, 1);
      expect(mapRepo.deleteByTopicCalls, 1);
      expect(cardRepo.cards, isEmpty);
      expect(guideRepo.guides, isEmpty);
      expect(mapRepo.maps, isEmpty);
    });
  });

  group('restore', () {
    test('re-creates the snapshot so a delete can be undone', () async {
      final snapshot = (await service.snapshotForSource('s1')).data!;
      await service.deleteForSource('s1');
      expect(cardRepo.cards.keys, ['fc-other']);

      final result = await service.restore(snapshot);

      expect(result.isSuccess, isTrue);
      expect(cardRepo.cards.keys, containsAll(['fc1', 'fc2', 'fc-other']));
      expect(guideRepo.guides.keys, containsAll(['sg1', 'sg-other']));
      expect(mapRepo.maps.keys, containsAll(['cm1', 'cm-other']));
    });

    test('attempts the remaining items and reports the first failure',
        () async {
      final snapshot = (await service.snapshotForSource('s1')).data!;
      cardRepo.failCreates = true;

      final result = await service.restore(snapshot);

      expect(result.isFailure, isTrue);
      expect(result.error, contains('flashcard create failed'));
      expect(guideRepo.guides.containsKey('sg1'), isTrue,
          reason: 'a card failure must not stop the guide restore');
      expect(mapRepo.maps.containsKey('cm1'), isTrue);
    });
  });

  test('removes only the linked lessons and restores them (#4110)', () async {
    final lessons = _FakeLessonRepo();
    for (final id in ['linked', 'other']) {
      await lessons.create(Lesson(
        id: id,
        subjectId: 's',
        topicId: 't',
        title: id,
        createdAt: DateTime(2026),
      ));
    }
    final service = SourceArtifactService(
      flashcardRepo: _FakeFlashcardRepo(),
      studyGuideRepo: _FakeStudyGuideRepo(),
      conceptMapRepo: _FakeConceptMapRepo(),
      lessonRepo: lessons,
    );

    final snapshot =
        await service.snapshotForSource('src', lessonIds: ['linked']);
    final deleted =
        await service.deleteForSource('src', lessonIds: ['linked']);
    expect(deleted.isSuccess, isTrue);
    expect(lessons.rows.keys, ['other']);

    await service.restore(snapshot.data!);
    expect(lessons.rows.keys, containsAll(['other', 'linked']));
  });
}
