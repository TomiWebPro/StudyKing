import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/subjects/presentation/subject_selection_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// In-memory stand-in for the Hive-backed [TopicRepository] so the seed
/// flow can run in a widget test without opening any box. Seed writes can
/// be made to fail or throw, and the rollback deletes are observable.
class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> storage = {};
  bool failCreate = false;
  bool throwOnCreate = false;

  List<Topic> get savedTopics => storage.values.toList();

  Result<void>? _guardWrite() {
    if (throwOnCreate) throw Exception('topic write crashed');
    if (failCreate) return Result.failure('topic write failed');
    return null;
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Topic topic) async {
    final failure = _guardWrite();
    if (failure != null) return failure;
    storage[topic.id] = topic;
    return Result.success(null);
  }

  // The seed flow writes through the atomic batch; keep it in memory so
  // the widget test exercises the screen flow without a Hive box.
  @override
  Future<Result<List<Topic>>> getAll() async =>
      Result.success(storage.values.toList());

  @override
  Future<Result<void>> putAllAtomically(List<Topic> topics) async {
    final failure = _guardWrite();
    if (failure != null) return failure;
    for (final topic in topics) {
      storage[topic.id] = topic;
    }
    return Result.success(null);
  }

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(
          storage.values.where((t) => t.subjectId == subjectId).toList());

  @override
  Future<Result<void>> delete(String key) async {
    storage.remove(key);
    return Result.success(null);
  }
}

class _FakeSubjectBox {
  final Map<String, Subject> _storage = {};
  Subject? get(String id) => _storage[id];
  Future<void> put(String id, Subject value) async => _storage[id] = value;
}

class _FakeSubjectRepository extends SubjectRepository {
  final _FakeSubjectBox _box;
  _FakeSubjectRepository(this._box);

  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.success(_box._storage.values.toList());

  @override
  Future<Result<Subject?>> get(String id) async => Result.success(_box.get(id));

  @override
  Future<Result<void>> create(Subject subject) async {
    await _box.put(subject.id, subject);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    _box._storage.remove(key);
    return Result.success(null);
  }
}

/// Fake that also captures the screen's `put` call (used to persist the
/// updated subject carrying its seeded topic IDs) into the in-memory box.
class _RecordingSubjectRepository extends _FakeSubjectRepository {
  _RecordingSubjectRepository(super.box);

  @override
  Future<Result<void>> put(String id, Subject value) async {
    await _box.put(id, value);
    return Result.success(null);
  }
}

/// Fake whose `put` write fails the way the real [Repository.put] does:
/// an internal catch turned into [Result.failure], never a thrown
/// exception.
class _PutFailingSubjectRepository extends _RecordingSubjectRepository {
  _PutFailingSubjectRepository(super.box);

  @override
  Future<Result<void>> put(String id, Subject value) async {
    return Result.failure('Hive write failed');
  }
}

/// The save flow gates the upload prompt on a configured API key
/// (secure storage). Fake a present key so the success path reaches
/// the upload prompt.
class _FakeSecureApiKeyService extends SecureApiKeyService {
  @override
  Future<Result<String>> getApiKey() async => Result.success('test-api-key');
}

class _TestNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _TestNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

Widget _buildTestApp(SubjectRepository repo, _FakeTopicRepository topicRepo) {
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
      topicRepositoryProvider.overrideWithValue(topicRepo),
      secureApiKeyServiceProvider
          .overrideWith((ref) => _FakeSecureApiKeyService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SubjectSelectionScreen(),
    ),
  );
}

Future<void> _pumpUntil(WidgetTester tester, Finder finder,
    {int maxPumps = 300}) async {
  for (var i = 0; i < maxPumps; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
  }
}

void main() {
  group('SubjectSelectionScreen write results', () {
    testWidgets(
        'shows error snackbar and rolls back subject and topics when attaching seed topics fails',
        (tester) async {
      final box = _FakeSubjectBox();
      final repo = _PutFailingSubjectRepository(box);
      final topicRepo = _FakeTopicRepository();

      await tester.pumpWidget(_buildTestApp(repo, topicRepo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await _pumpUntil(tester, find.textContaining('Error saving subject:'));

      // The failed put is reported instead of the success dialogs.
      expect(find.textContaining('Error saving subject:'), findsOneWidget);
      expect(find.text('Topics Created'), findsNothing);
      expect(find.text('Subject created successfully'), findsNothing);

      // #1394: the half-committed create is compensated - both the
      // subject and the seed topics written before the failed attach
      // are deleted, so a retry cannot leave a duplicate subject.
      expect((await repo.getAll()).data, isEmpty);
      expect(topicRepo.storage, isEmpty);
    });

    testWidgets('seed failure rolls back and a retry creates exactly one subject',
        (tester) async {
      final box = _FakeSubjectBox();
      final repo = _RecordingSubjectRepository(box);
      final topicRepo = _FakeTopicRepository()..failCreate = true;

      await tester.pumpWidget(_buildTestApp(repo, topicRepo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await _pumpUntil(tester, find.textContaining('Error saving subject:'));

      expect(find.textContaining('Error saving subject:'), findsOneWidget);
      expect(find.text('Topics Created'), findsNothing);
      expect(find.text('Subject created successfully'), findsNothing);
      expect((await repo.getAll()).data, isEmpty,
          reason: 'the failed create must be rolled back');

      // Retry with a working topics repository: exactly one subject.
      topicRepo.failCreate = false;
      await tester.tap(find.text('Save'));
      await tester.pump();
      await _pumpUntil(tester, find.text('Topics Created'));
      expect(find.text('Topics Created'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pump();
      await _pumpUntil(tester, find.text('Subject created successfully'));
      expect(find.text('Subject created successfully'), findsOneWidget);
      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final subjects = (await repo.getAll()).data!;
      expect(subjects, hasLength(1),
          reason: 'retry must not duplicate the subject');
    });

    testWidgets(
        'thrown seed exception shows error, rolls back, and skips success dialogs',
        (tester) async {
      final box = _FakeSubjectBox();
      final repo = _RecordingSubjectRepository(box);
      final topicRepo = _FakeTopicRepository()..throwOnCreate = true;

      await tester.pumpWidget(_buildTestApp(repo, topicRepo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await _pumpUntil(tester, find.textContaining('Error saving subject:'));

      // A thrown seed error must not fall through into the success
      // dialogs or the upload prompt (#1394).
      expect(find.textContaining('Error saving subject:'), findsOneWidget);
      expect(find.text('Topics Created'), findsNothing);
      expect(find.text('Subject created successfully'), findsNothing);
      expect(find.text('No thanks'), findsNothing);
      expect((await repo.getAll()).data, isEmpty);
    });
  });
}
