import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';

class _FakeSubjectRepository extends SubjectRepository {
  final Map<String, Subject> _storage = {};
  bool throwOnGetAll = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Subject?>> get(String key) async =>
      Result.success(_storage[key]);

  @override
  Future<Result<List<Subject>>> getAll() async {
    if (throwOnGetAll) return Result.failure('get_all_failed');
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<void>> put(String key, Subject item) async {
    _storage[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    _storage.remove(key);
    return Result.success(null);
  }
}

class _FakeSessionRepository extends SessionRepository {
  final Map<String, Session> _storage = {};
  bool failOnRead = false;
  int getBySubjectCalls = 0;

  @override
  Future<Result<List<Session>>> getAll() async =>
      Result.success(_storage.values.toList());

  @override
  Future<Result<List<Session>>> getBySubject(String subjectId) async {
    getBySubjectCalls++;
    if (failOnRead) return Result.failure('box read failed');
    final sessions =
        _storage.values.where((s) => s.subjectId == subjectId).toList();
    return Result.success(sessions);
  }

  void seed(Session session) => _storage[session.id] = session;
}

class _FakeReviews extends SpacedRepetitionService {
  _FakeReviews(this.due)
    : super(questionRepo: QuestionRepository(), attemptRepo: AttemptRepository());

  /// Null when it cannot be read.
  final Map<String, int>? due;

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async =>
      due == null ? Result.failure('box closed') : Result.success(due![subjectId]!);
}

class _TestNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository _repo;

  _TestNotifier(this._repo);

  @override
  Future<SubjectRepository> build() async => _repo;
}

Subject _subject({
  required String id,
  String name = 'Test Subject',
}) {
  return Subject(id: id, name: name);
}

Session _session({
  required String id,
  required String subjectId,
}) {
  return Session(
    id: id,
    studentId: 'student-1',
    subjectId: subjectId,
    startTime: DateTime(2026, 5, 18),
  );
}

void main() {
  group('subjectListProvider', () {
    test('returns subjects from repository', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));
      await fakeRepo.put('s2', _subject(id: 's2', name: 'Physics'));

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
      ]);
      addTearDown(container.dispose);

      final subjects = await container.read(subjectListProvider.future);

      expect(subjects, hasLength(2));
      expect(subjects[0].name, 'Math');
      expect(subjects[1].name, 'Physics');
    });

    test('returns empty list when repository has no subjects', () async {
      final fakeRepo = _FakeSubjectRepository();

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
      ]);
      addTearDown(container.dispose);

      final subjects = await container.read(subjectListProvider.future);

      expect(subjects, isEmpty);
    });

    test('returns empty list when repository returns null data', () async {
      final fakeRepo = _FakeSubjectRepository();

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
      ]);
      addTearDown(container.dispose);

      final subjects = await container.read(subjectListProvider.future);

      expect(subjects, isEmpty);
    });

    test('propagates repository getAll failure as an error, not an empty list',
        () async {
      final fakeRepo = _FakeSubjectRepository();
      fakeRepo.throwOnGetAll = true;

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
      ]);
      addTearDown(container.dispose);

      await expectLater(
        container.read(subjectListProvider.future),
        throwsA(isA<StateError>()),
      );
      expect(container.read(subjectListProvider).hasError, isTrue);
      expect(container.read(subjectListProvider).hasValue, isFalse);
    });

    test('injected fake repo is used by the provider', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s-injected', _subject(id: 's-injected', name: 'Injected'));

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
      ]);
      addTearDown(container.dispose);

      final subjects = await container.read(subjectListProvider.future);

      expect(subjects, hasLength(1));
      expect(subjects[0].id, 's-injected');
    });

    test('provider is loading before repo is ready', () {
      final fakeRepo = _FakeSubjectRepository();

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
      ]);
      addTearDown(container.dispose);

      expect(container.read(subjectListProvider).isLoading, isTrue);
    });
  });

  group('subjectDigestProvider', () {
    Future<ProviderContainer> open(
      Map<String, int>? due, {
      bool failOnRead = false,
    }) async {
      final subjects = _FakeSubjectRepository();
      await subjects.put('s1', _subject(id: 's1', name: 'Math'));
      await subjects.put('s2', _subject(id: 's2', name: 'Physics'));
      final sessions = _FakeSessionRepository()..failOnRead = failOnRead;
      for (final (id, day) in [('a', 3), ('b', 21), ('c', 9)]) {
        sessions.seed(
          Session(
            id: id,
            studentId: 'student-1',
            subjectId: 's1',
            startTime: DateTime(2026, 12, day),
          ),
        );
      }
      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(() => _TestNotifier(subjects)),
        sessionRepositoryProvider.overrideWith((ref) => sessions),
        spacedRepetitionServiceProvider.overrideWithValue(_FakeReviews(due)),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    test('tells what is due, and when it was studied last', () async {
      final container = await open({'s1': 4, 's2': 0});
      expect(await container.read(subjectDigestProvider.future), {
        's1': (due: 4, last: DateTime(2026, 12, 21)),
        's2': (due: 0, last: null),
      });
    });

    test('is an error, and not nothing, when it cannot be read', () async {
      for (final container in [
        await open(null),
        await open({'s1': 4, 's2': 0}, failOnRead: true),
      ]) {
        await expectLater(
          container.read(subjectDigestProvider.future),
          throwsA(isA<StateError>()),
        );
        expect(container.read(subjectDigestProvider).hasValue, isFalse);
      }
    });
  });

  group('subjectSessionCountsProvider', () {
    test('returns correct session counts per subject', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));
      await fakeRepo.put('s2', _subject(id: 's2', name: 'Physics'));

      final fakeSessionRepo = _FakeSessionRepository();
      fakeSessionRepo.seed(_session(id: 'sess1', subjectId: 's1'));
      fakeSessionRepo.seed(_session(id: 'sess2', subjectId: 's1'));
      fakeSessionRepo.seed(_session(id: 'sess3', subjectId: 's2'));

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) => fakeSessionRepo),
      ]);
      addTearDown(container.dispose);

      final counts = await container.read(subjectSessionCountsProvider.future);

      expect(counts, hasLength(2));
      expect(counts['s1'], 2);
      expect(counts['s2'], 1);
    });

    test('returns zero counts when no sessions exist', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));

      final fakeSessionRepo = _FakeSessionRepository();

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) => fakeSessionRepo),
      ]);
      addTearDown(container.dispose);

      final counts = await container.read(subjectSessionCountsProvider.future);

      expect(counts, hasLength(1));
      expect(counts['s1'], 0);
    });

    test('returns empty map when no subjects exist', () async {
      final fakeRepo = _FakeSubjectRepository();
      final fakeSessionRepo = _FakeSessionRepository();

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) => fakeSessionRepo),
      ]);
      addTearDown(container.dispose);

      final counts = await container.read(subjectSessionCountsProvider.future);

      expect(counts, isEmpty);
    });

    test('injected session repo is used by the provider', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));

      final fakeSessionRepo = _FakeSessionRepository();
      fakeSessionRepo.seed(_session(id: 'sess1', subjectId: 's1'));

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) => fakeSessionRepo),
      ]);
      addTearDown(container.dispose);

      final counts = await container.read(subjectSessionCountsProvider.future);

      expect(counts['s1'], 1);
    });

    test('uses the same subject list as subjectListProvider', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));

      final fakeSessionRepo = _FakeSessionRepository();

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) => fakeSessionRepo),
      ]);
      addTearDown(container.dispose);

      final subjects = await container.read(subjectListProvider.future);
      final counts = await container.read(subjectSessionCountsProvider.future);

      expect(subjects, hasLength(1));
      expect(counts.keys, equals(subjects.map((s) => s.id).toSet()));
    });

    test('read failure surfaces as error, not a zero count (#953)', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));

      final fakeSessionRepo = _FakeSessionRepository()..failOnRead = true;

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) => fakeSessionRepo),
      ]);
      addTearDown(container.dispose);

      await expectLater(
        container.read(subjectSessionCountsProvider.future),
        throwsA(isA<StateError>()),
      );
      expect(
        container.read(subjectSessionCountsProvider).hasError,
        isTrue,
      );
    });

    test('single shared session repo serves every subject (#953)', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));
      await fakeRepo.put('s2', _subject(id: 's2', name: 'Physics'));
      await fakeRepo.put('s3', _subject(id: 's3', name: 'Chemistry'));

      var overrideBuilds = 0;
      final fakeSessionRepo = _FakeSessionRepository();
      fakeSessionRepo.seed(_session(id: 'sess1', subjectId: 's2'));

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) {
          overrideBuilds++;
          return fakeSessionRepo;
        }),
      ]);
      addTearDown(container.dispose);

      final counts = await container.read(subjectSessionCountsProvider.future);

      expect(counts, {'s1': 0, 's2': 1, 's3': 0});
      expect(fakeSessionRepo.getBySubjectCalls, 3);
      expect(overrideBuilds, 1);
      expect(
        identical(container.read(sessionRepositoryProvider), fakeSessionRepo),
        isTrue,
      );
    });

    test('handles multiple sessions for the same subject', () async {
      final fakeRepo = _FakeSubjectRepository();
      await fakeRepo.put('s1', _subject(id: 's1', name: 'Math'));

      final fakeSessionRepo = _FakeSessionRepository();
      for (int i = 0; i < 10; i++) {
        fakeSessionRepo.seed(
          _session(id: 'sess$i', subjectId: 's1'),
        );
      }

      final container = ProviderContainer(overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _TestNotifier(fakeRepo),
        ),
        sessionRepositoryProvider.overrideWith((ref) => fakeSessionRepo),
      ]);
      addTearDown(container.dispose);

      final counts = await container.read(subjectSessionCountsProvider.future);

      expect(counts['s1'], 10);
    });
  });
}
