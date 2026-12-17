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
import 'package:studyking/features/subjects/data/adapters.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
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

/// Fake whose [create] fails the way the real [Repository.put] does after a
/// Hive error: a [Result.failure], never a thrown exception. Records the
/// attempted subject so the test can inspect the rolled-back seed topics.
class _CreateFailingSubjectRepository extends _FakeSubjectRepository {
  _CreateFailingSubjectRepository(super.box);

  Subject? attempted;

  @override
  Future<Result<void>> create(Subject subject) async {
    attempted = subject;
    return Result.failure('Hive write failed');
  }
}

/// Topic repository whose writes always fail, mirroring the real one's
/// internal catch → [Result.failure] contract.
class _FailingTopicRepository extends TopicRepository {
  int createCalls = 0;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Topic topic) async {
    createCalls++;
    return Result.failure('Hive write failed');
  }
}

class _TestNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _TestNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

Widget _buildTestApp(SubjectRepository repo, {TopicRepository? topicRepo}) {
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
      if (topicRepo != null)
        topicRepositoryProvider.overrideWithValue(topicRepo),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SubjectSelectionScreen(),
    ),
  );
}

/// Pumps frames while running the real event loop until [finder] matches.
Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 300; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
  }
}

void main() {
  group('SubjectSelectionScreen write results', () {
    late Directory hiveDir;

    setUpAll(() async {
      hiveDir = Directory.systemTemp.createTempSync('subject_selection_write_');
      Hive.init(hiveDir.path);
      registerSubjectsAdapters();
      await TopicRepository().init();
    });

    // No tearDownAll: Hive.close() awaits the box's frame
    // writer, whose stream subscription lives in the test's
    // fake-async zone and cannot be flushed from here. The
    // temp directory is per test-file process and cleaned up
    // by the OS.

    testWidgets('a seed-topic failure aborts the save and leaves no subject behind',
        (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);
      final topicRepo = _FailingTopicRepository();

      await tester.pumpWidget(_buildTestApp(repo, topicRepo: topicRepo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await _pumpUntil(tester, find.textContaining('Error saving subject:'));

      // The failed seed is reported instead of the success dialogs.
      expect(find.textContaining('Error saving subject:'), findsOneWidget);
      expect(find.text('Topics Created'), findsNothing);
      expect(find.text('Subject created successfully'), findsNothing);

      // The first seed write failed, so the subject was never created and
      // a retry cannot produce a duplicate.
      expect(topicRepo.createCalls, 1);
      final subjects = await repo.getAll();
      expect(subjects.data, isEmpty);
    });

    testWidgets('a subject write failure rolls back the seeded topics', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _CreateFailingSubjectRepository(box);
      await tester.runAsync(() => Hive.box<Topic>(HiveBoxNames.topics).clear());

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await _pumpUntil(tester, find.textContaining('Error saving subject:'));

      expect(find.textContaining('Error saving subject:'), findsOneWidget);
      expect(find.text('Topics Created'), findsNothing);
      expect(find.text('Subject created successfully'), findsNothing);

      // The subject write failed after seeding: its topics were rolled
      // back, so no unlinked seed topics are left behind.
      expect(repo.attempted, isNotNull);
      final orphaned = Hive.box<Topic>(HiveBoxNames.topics)
          .values
          .where((t) => t.subjectId == repo.attempted!.id)
          .toList();
      expect(orphaned, isEmpty);
      final subjects = await repo.getAll();
      expect(subjects.data, isEmpty);
    });
  });
}
