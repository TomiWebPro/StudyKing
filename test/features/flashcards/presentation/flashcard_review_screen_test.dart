import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider;
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/presentation/flashcard_review_screen.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/features/sessions/providers/session_providers.dart'
    show sessionRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Hand-written fake for [FlashcardRepository] — no Hive I/O, per AGENTS.md.
class _FakeFlashcardRepository extends FlashcardRepository {
  final Map<String, Flashcard> storage = {};
  int getAllCalls = 0;
  int saveCalls = 0;
  bool failGetAll = false;
  bool failSave = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  bool get isOpen => true;

  @override
  Future<Result<List<Flashcard>>> getAll() async {
    getAllCalls++;
    if (failGetAll) return Result.failure('deck unavailable');
    return Result.success(storage.values.toList());
  }

  @override
  Future<Result<Flashcard?>> get(String id) async {
    return Result.success(storage[id]);
  }

  @override
  Future<Result<void>> save(String key, Flashcard item) async {
    saveCalls++;
    if (failSave) return Result.failure('save failed');
    storage[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Flashcard flashcard) async {
    storage[flashcard.id] = flashcard;
    return Result.success(null);
  }
}

Flashcard _card({
  required String id,
  required String front,
  required String back,
  DateTime? nextReview,
}) {
  return Flashcard(
    id: id,
    sourceId: 'src1',
    topicId: 't1',
    subjectId: 'sub1',
    front: front,
    back: back,
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
    nextReview: nextReview,
  );
}

Widget _buildApp(
  _FakeFlashcardRepository repo, {
  _RecordingMasteryService? mastery,
  _RecordingSessionRepository? sessions,
}) {
  return ProviderScope(
    overrides: [
      flashcardRepoProvider.overrideWithValue(repo),
      masteryGraphServiceProvider.overrideWithValue(
        mastery ?? _RecordingMasteryService(),
      ),
      sessionRepositoryProvider.overrideWithValue(
        sessions ?? _RecordingSessionRepository(),
      ),
      studentIdServiceProvider.overrideWithValue(_FixedStudentIdService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const FlashcardReviewScreen(),
    ),
  );
}

class _RecordingMasteryService extends MasteryGraphService {
  final List<String> topics = [];

  @override
  Future<Result<void>> recordTopicAttempt({
    required String studentId,
    required String topicId,
    required bool isCorrect,
    required int confidence,
    required int timeSpentMs,
    String? subtopicId,
    String? subjectId,
  }) async {
    topics.add(topicId);
    return Result.success(null);
  }
}

class _RecordingSessionRepository extends SessionRepository {
  final List<Session> saved = [];

  @override
  Future<Result<void>> save(String key, Session session) async {
    saved.add(session);
    return Result.success(null);
  }
}

class _FixedStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('student-1');
}

void main() {
  group('FlashcardReviewScreen', () {
    testWidgets('shows the first due card and reveals the answer on tap', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository();
      await repo.create(
        _card(id: 'fc1', front: 'Capital of France?', back: 'Paris'),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Capital of France?'), findsOneWidget);
      expect(find.text('Paris'), findsNothing);

      await tester.tap(find.text('Capital of France?'));
      await tester.pumpAndSettle();

      expect(find.text('Paris'), findsOneWidget);
      expect(find.text('Again'), findsOneWidget);
      expect(find.text('Good'), findsOneWidget);
    });

    testWidgets(
      'records the grade through SM-2 and advances to the next card',
      (tester) async {
        final repo = _FakeFlashcardRepository();
        await repo.create(
          _card(id: 'fc1', front: 'First front', back: 'First back'),
        );
        await repo.create(
          _card(id: 'fc2', front: 'Second front', back: 'Second back'),
        );

        await tester.pumpWidget(_buildApp(repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Show answer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Good'));
        await tester.pumpAndSettle();

        expect(repo.saveCalls, 1);
        final saved = repo.storage['fc1']!;
        expect(
          saved.nextReview,
          isNotNull,
          reason: 'a graded card must be scheduled for its next review',
        );
        expect(
          saved.mastery,
          0.0,
          reason: 'mastery moved to the mastery graph, not the card row',
        );
        expect(find.text('First front'), findsNothing);
        expect(find.text('Second front'), findsOneWidget);
      },
    );

    testWidgets(
      'a graded review reaches topic mastery and study sessions',
      (tester) async {
        final repo = _FakeFlashcardRepository();
        await repo.create(
          _card(id: 'fc1', front: 'Capital?', back: 'Paris'),
        );
        final mastery = _RecordingMasteryService();
        final sessions = _RecordingSessionRepository();

        await tester.pumpWidget(
          _buildApp(repo, mastery: mastery, sessions: sessions),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Show answer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Easy'));
        await tester.pumpAndSettle();

        expect(mastery.topics, ['t1']);
        expect(sessions.saved, hasLength(1));
        expect(sessions.saved.single.questionsAnswered, 1);
      },
    );

    testWidgets('shows the empty state when no cards are due', (tester) async {
      final repo = _FakeFlashcardRepository();
      await repo.create(
        _card(
          id: 'fc1',
          front: 'Future card',
          back: 'Later',
          nextReview: DateTime.now().add(const Duration(days: 10)),
        ),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('No flashcards due'), findsOneWidget);
      expect(find.text('Future card'), findsNothing);
    });

    testWidgets('offers a retry when the deck cannot be loaded', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository()..failGetAll = true;

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Could not load flashcards.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      repo.failGetAll = false;
      await repo.create(_card(id: 'fc1', front: 'Recovered', back: 'Answer'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Recovered'), findsOneWidget);
      expect(find.text('Could not load flashcards.'), findsNothing);
    });

    testWidgets('does not advance the card when the review cannot be saved', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository()..failSave = true;
      await repo.create(
        _card(id: 'fc1', front: 'Sticky front', back: 'Sticky back'),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();

      expect(
        find.text('Could not save this review. Please try again.'),
        findsOneWidget,
      );
      expect(
        find.text('Sticky front'),
        findsOneWidget,
        reason: 'an unsaved review must not silently consume the card',
      );
    });

    testWidgets('shows a completion summary after the last card', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository();
      await repo.create(
        _card(id: 'fc1', front: 'Only front', back: 'Only back'),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Easy'));
      await tester.pumpAndSettle();

      expect(find.textContaining('you reviewed 1 card'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
    });
  });
}
