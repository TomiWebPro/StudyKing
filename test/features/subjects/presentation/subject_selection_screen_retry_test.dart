import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/subjects/data/adapters.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/presentation/subject_selection_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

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
}

/// Create succeeds, but the first seed-attach [put] fails and the form stays
/// open; later puts work (#2532).
class _FailingOncePutSubjectRepository extends _FakeSubjectRepository {
  _FailingOncePutSubjectRepository(super.box);

  int createCalls = 0;
  int putCalls = 0;
  final List<String> putIds = [];

  @override
  Future<Result<void>> create(Subject subject) async {
    createCalls++;
    return super.create(subject);
  }

  @override
  Future<Result<void>> put(String id, Subject value) async {
    putCalls++;
    putIds.add(id);
    if (putCalls == 1) return Result.failure('simulated attach failure');
    await _box.put(id, value);
    return Result.success(null);
  }
}

/// The save flow gates the upload prompt on a configured API key
/// (secure storage). Fake a present key so the flow never touches the
/// platform secure-storage channel.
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

Widget _buildTestApp(SubjectRepository repo) {
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
      secureApiKeyServiceProvider
          .overrideWith((ref) => _FakeSecureApiKeyService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.upload) {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Upload Mock')),
            settings: settings,
          );
        }
        if (settings.name == AppRoutes.subjectDetail) {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Subject Detail Mock')),
            settings: settings,
          );
        }
        return null;
      },
      home: const SubjectSelectionScreen(),
    ),
  );
}

void main() {
  group('SubjectSelectionScreen partial-save retry', () {
    late Directory hiveDir;

    setUpAll(() async {
      hiveDir = Directory.systemTemp.createTempSync('subject_selection_retry_');
      Hive.init(hiveDir.path);
      registerSubjectsAdapters();
      await TopicRepository().init();
    });

    // No tearDownAll: Hive.close() awaits the box's frame writer, whose
    // stream subscription lives in the test's fake-async zone and cannot
    // be flushed from here (same rationale as the write-result test file).

    int seedRecordCount(CurriculumSeedEntry entry) => entry.topics
        .fold(0, (sum, topic) => sum + 1 + topic.subtopics.length);

    testWidgets(
        'a retry after a seed-attach failure updates the same subject '
        '(#2532)', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FailingOncePutSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
      await tester.pump();

      // First save: the subject row is created and the seed topics are
      // persisted, then the attach put fails and the form stays open.
      await tester.tap(find.text('Save'));
      await tester.pump();
      for (var i = 0; i < 300 && repo.putCalls == 0; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
      }
      expect(repo.createCalls, 1);
      expect(repo.putCalls, 1);
      expect(box._storage, hasLength(1));
      final seededTopicCount = Hive.box<Topic>(HiveBoxNames.topics).length;
      expect(
        seededTopicCount,
        seedRecordCount(findSeedEntry('IB Chemistry')!),
      );

      // Let the failed save settle back to the form.
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }

      // Retry: must update the row created above instead of inserting a
      // second subject, and must not seed the topics again.
      await tester.tap(find.text('Save'));
      await tester.pump();
      for (var i = 0;
          i < 300 &&
              (repo.putCalls < 2 ||
                  find.text('Topics Created').evaluate().isEmpty);
          i++) {
        await tester.pump(const Duration(milliseconds: 10));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
      }

      expect(repo.createCalls, 1,
          reason: 'the retry must update the existing subject');
      expect(repo.putIds.toSet(), hasLength(1),
          reason: 'every put must target the same subject id');
      expect(box._storage, hasLength(1),
          reason: 'no second subject row after the retry');
      expect(Hive.box<Topic>(HiveBoxNames.topics).length, seededTopicCount,
          reason: 'seed topics must not be duplicated by the retry');
    });
  });
}
