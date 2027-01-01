import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdValueProvider;
import 'package:studyking/core/providers/study_progress_provider.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart' show attemptRepositoryProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart' show sessionRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../helpers/fakes.dart' show FakeSessionRepository;

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts;

  _FakeAttemptRepository(this._attempts);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success(
      _attempts.where((a) => a.studentId == studentId).toList(),
    );
  }
}

class _FailingAttemptRepository extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.failure('Storage error');
  }
}

void main() {
  group('studyProgressTrackerProvider', () {
    test('constructs StudyProgressTracker with default dependencies', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final tracker = container.read(studyProgressTrackerProvider);
      expect(tracker, isA<StudyProgressTracker>());
    });

    // The advice for a student without attempts shows which language the
    // tracker was built with.
    Future<String> firstAdvice(AppLocalizations? l10n) async {
      final container = ProviderContainer(
        overrides: [
          l10nProvider.overrideWith((ref) => l10n),
          attemptRepositoryProvider
              .overrideWithValue(_FakeAttemptRepository([])),
          sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
        ],
      );
      addTearDown(container.dispose);
      final advice = await container
          .read(studyProgressTrackerProvider)
          .getRecommendations('me');
      return advice.data!.first['message'] as String;
    }

    test('falls back to en locale when l10nProvider is null', () async {
      expect(
        await firstAdvice(null),
        lookupAppLocalizations(const Locale('en')).mentorNoPracticeData,
      );
    });

    test('returns same instance on repeated reads', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());

      final tracker1 = container.read(studyProgressTrackerProvider);
      final tracker2 = container.read(studyProgressTrackerProvider);
      expect(tracker1, same(tracker2));
    });

    test('applies provided localization via override', () async {
      final es = lookupAppLocalizations(const Locale('es'));
      expect(await firstAdvice(es), es.mentorNoPracticeData);
    });

    group('studyTotalsProvider', () {
      Future<StudyTotals?> read(AttemptRepository attempts, String id) async {
        final container = ProviderContainer(
          overrides: [
            attemptRepositoryProvider.overrideWithValue(attempts),
            sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
            studentIdValueProvider.overrideWithValue(id),
          ],
        );
        addTearDown(container.dispose);
        container.listen(studyTotalsProvider, (_, _) {});
        return container.read(studyTotalsProvider.future);
      }

      test('counts what this student answered', () async {
        final attempts = _FakeAttemptRepository([
          for (final (id, student) in [('a', 'me'), ('b', 'me'), ('c', 'you')])
            StudentAttempt(
              id: id,
              studentId: student,
              questionId: 'q$id',
              subjectId: 'sub1',
              isCorrect: true,
              timestamp: DateTime.now(),
              timeSpentMs: 60000,
            ),
        ]);
        final totals = await read(attempts, 'me');
        expect(totals!.questions, 2);
        expect(totals.time.inMinutes, closeTo(2, 1));
      });

      test('says nothing when it cannot know', () async {
        expect(await read(_FailingAttemptRepository(), 'me'), isNull);
        expect(await read(_FakeAttemptRepository([]), ''), isNull);
      });
    });

    group('behavioral: dependency wiring', () {
      test('uses overridden attemptRepository for getOverallStats', () async {
        final now = DateTime.now();
        final fakeRepo = _FakeAttemptRepository([
          StudentAttempt(
            id: 'a1',
            studentId: 'stu1',
            questionId: 'q1',
            subjectId: 'sub1',
            isCorrect: true,
            timestamp: now,
            userAnswer: 'correct',
            timeSpentMs: 5000,
          ),
          StudentAttempt(
            id: 'a2',
            studentId: 'stu1',
            questionId: 'q2',
            subjectId: 'sub1',
            isCorrect: false,
            timestamp: now,
            userAnswer: 'wrong',
            timeSpentMs: 3000,
          ),
        ]);
        final container = ProviderContainer(
          overrides: [
            attemptRepositoryProvider.overrideWithValue(fakeRepo),
            sessionRepositoryProvider.overrideWithValue(FakeSessionRepository()),
          ],
        );
        addTearDown(() => container.dispose());

        final tracker = container.read(studyProgressTrackerProvider);
        final stats = await tracker.getOverallStats('stu1');
        expect(stats.data!['totalAttempts'], 2);
        expect(stats.data!['correctAttempts'], 1);
        expect(stats.data!['accuracy'], 50);
      });

      test('error-state: handles attemptRepo failure gracefully', () async {
        final failingRepo = _FailingAttemptRepository();
        final container = ProviderContainer(
          overrides: [
            attemptRepositoryProvider.overrideWithValue(failingRepo),
          ],
        );
        addTearDown(() => container.dispose());

        final tracker = container.read(studyProgressTrackerProvider);
        final stats = await tracker.getOverallStats('stu1');
        expect(stats.isFailure, isTrue);
      });
    });
  });

  group('createStudyProgressTracker (single construction point)', () {
    test('builds a working tracker with the English l10n fallback', () async {
      final tracker = createStudyProgressTracker(
        attemptRepo: _FakeAttemptRepository(const []),
        debugName: 'test',
      );

      final stats = await tracker.getOverallStats('stu1');
      expect(stats.isSuccess, isTrue);
      expect(stats.data!['totalAttempts'], 0);
    });

    test('is the only place in lib/ that constructs StudyProgressTracker', () {
      // Guard for the #833/#1743 rework: every consumer must go through
      // createStudyProgressTracker so a new dependency is added once and
      // cannot be silently forgotten in one hand-wired copy.
      // Constructor calls only: `createStudyProgressTracker(` is the factory.
      final constructorCall = RegExp(r'(^|[^a-zA-Z])StudyProgressTracker\(');
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        // Windows lists paths with backslashes.
        final path = entity.path.replaceAll(r'\', '/');
        if (path.endsWith('core/services/study_progress_tracker.dart') ||
            path.endsWith('core/providers/study_progress_provider.dart')) {
          continue;
        }
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (constructorCall.hasMatch(lines[i])) {
            offenders.add('$path:${i + 1}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'Construct StudyProgressTracker via createStudyProgressTracker '
            '(lib/core/providers/study_progress_provider.dart) instead of '
            'hand-wiring another copy.',
      );
    });
  });
}
