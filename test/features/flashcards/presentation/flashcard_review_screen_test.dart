import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';
import 'package:studyking/features/flashcards/presentation/flashcard_review_screen.dart';
import 'package:studyking/features/flashcards/providers/flashcard_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Hand-written per-student state fake — no Hive I/O, per AGENTS.md.
class _FakeReviewStateRepository extends FlashcardReviewStateRepository {
  final Map<String, FlashcardReviewState> storage = {};
  bool failSave = false;

  @override
  Future<Result<FlashcardReviewState?>> getState(
    String studentId,
    String cardId,
  ) async => Result.success(
    storage[FlashcardReviewState.keyFor(studentId, cardId)],
  );

  @override
  Future<Result<void>> saveState(FlashcardReviewState state) async {
    if (failSave) return Result.failure('save failed');
    storage[state.storageKey] = state;
    return Result.success(null);
  }

  @override
  Future<Result<Map<String, FlashcardReviewState>>> getAllForStudent(
    String studentId,
  ) async => Result.success({
    for (final state in storage.values)
      if (state.studentId == studentId) state.cardId: state,
  });
}

/// Hand-written fake for [FlashcardRepository] — no Hive I/O, per AGENTS.md.
class _FakeFlashcardRepository extends FlashcardRepository {
  _FakeFlashcardRepository(this.states)
    : super(reviewStateRepository: states);

  final _FakeReviewStateRepository states;
  final Map<String, Flashcard> storage = {};
  int getAllCalls = 0;
  bool failGetAll = false;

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
  Future<Result<void>> create(Flashcard flashcard) async {
    storage[flashcard.id] = flashcard;
    return Result.success(null);
  }
}

Flashcard _card({
  required String id,
  required String front,
  required String back,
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
  );
}

Future<void> _seedState(
  _FakeReviewStateRepository states,
  String cardId, {
  DateTime? nextReview,
}) => states.saveState(
  FlashcardReviewState(
    studentId: 'test-student',
    cardId: cardId,
    nextReview: nextReview,
    updatedAt: DateTime(2020),
  ),
);

Widget _buildApp(_FakeFlashcardRepository repo) {
  return ProviderScope(
    overrides: [
      flashcardRepoProvider.overrideWithValue(repo),
      flashcardReviewStateRepoProvider.overrideWithValue(repo.states),
      studentIdValueProvider.overrideWithValue('test-student'),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const FlashcardReviewScreen(),
    ),
  );
}

/// Mirrors the dashboard: it watches [flashcardDueCountProvider] and stays in
/// the tree (kept alive under the pushed route) while a review is in progress.
class _DueCountHost extends ConsumerWidget {
  const _DueCountHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = ref.watch(flashcardDueCountProvider).valueOrNull;
    return Scaffold(
      body: Column(
        children: [
          Text('due:${due ?? 'loading'}'),
          ElevatedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const FlashcardReviewScreen(),
              ),
            ),
            child: const Text('Review'),
          ),
        ],
      ),
    );
  }
}

Widget _buildHostApp(_FakeFlashcardRepository repo) {
  return ProviderScope(
    overrides: [
      flashcardRepoProvider.overrideWithValue(repo),
      flashcardReviewStateRepoProvider.overrideWithValue(repo.states),
      studentIdValueProvider.overrideWithValue('test-student'),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const _DueCountHost(),
    ),
  );
}

/// Number of (non-overlapping) occurrences of [needle] in [haystack].
int _occurrences(String haystack, String needle) =>
    haystack.split(needle).length - 1;

void main() {
  group('FlashcardReviewScreen', () {
    testWidgets('shows the first due card and reveals the answer on tap', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
      await repo.create(
        _card(id: 'fc1', front: 'Capital of France?', back: 'Paris'),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Capital of France?'), findsOneWidget);
      expect(find.text('Paris'), findsNothing);

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();

      expect(find.text('Paris'), findsOneWidget);
      expect(find.text('Again'), findsOneWidget);
      expect(find.text('Good'), findsOneWidget);
    });

    testWidgets('revealing the answer moves focus onto it (#3805)', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
      await repo.create(
        _card(id: 'fc1', front: 'Capital of France?', back: 'Paris'),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      final showAnswer = find.text('Show answer');
      Focus.of(tester.element(showAnswer)).requestFocus();
      await tester.pump();
      expect(Focus.of(tester.element(showAnswer)).hasFocus, isTrue);

      await tester.tap(showAnswer);
      await tester.pumpAndSettle();

      final answerFocus = tester.widget<Focus>(
        find.byKey(const ValueKey('flashcard-answer-focus')),
      );
      expect(
        answerFocus.focusNode?.hasFocus,
        isTrue,
        reason:
            'the focused Show-answer button is gone; the revealed '
            'answer must receive focus so it is announced',
      );
    });

    testWidgets(
      'records the grade through SM-2 and advances to the next card',
      (tester) async {
        final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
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

        final saved =
            repo.states.storage[FlashcardReviewState.keyFor(
              'test-student',
              'fc1',
            )]!;
        expect(
          saved.nextReview,
          isNotNull,
          reason: 'a graded card must be scheduled for its next review',
        );
        expect(saved.mastery, greaterThan(0));
        expect(find.text('First front'), findsNothing);
        expect(find.text('Second front'), findsOneWidget);
      },
    );

    testWidgets('shows the empty state when no cards are due', (tester) async {
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
      await repo.create(_card(id: 'fc1', front: 'Future card', back: 'Later'));
      await _seedState(
        repo.states,
        'fc1',
        nextReview: DateTime.now().add(const Duration(days: 10)),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('No flashcards due'), findsOneWidget);
      expect(find.text('Future card'), findsNothing);
    });

    testWidgets('offers a retry when the deck cannot be loaded', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository())..failGetAll = true;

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
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
      await repo.create(
        _card(id: 'fc1', front: 'Sticky front', back: 'Sticky back'),
      );
      repo.states.failSave = true;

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

    testWidgets('refreshes the due count after grading a card', (tester) async {
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
      await repo.create(
        _card(id: 'fc1', front: 'First front', back: 'First back'),
      );
      await repo.create(
        _card(id: 'fc2', front: 'Second front', back: 'Second back'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            flashcardRepoProvider.overrideWithValue(repo),
            flashcardReviewStateRepoProvider.overrideWithValue(repo.states),
            studentIdValueProvider.overrideWithValue('test-student'),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Column(
              children: [
                const Expanded(child: FlashcardReviewScreen()),
                Consumer(
                  builder: (context, ref, _) {
                    final due = ref.watch(flashcardDueCountProvider);
                    return Text('due-count:${due.valueOrNull ?? -1}');
                  },
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('due-count:2'), findsOneWidget);

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();

      expect(
        repo.states.storage.containsKey(
          FlashcardReviewState.keyFor('test-student', 'fc1'),
        ),
        isTrue,
      );
      expect(
        find.text('due-count:1'),
        findsOneWidget,
        reason:
            'grading must invalidate the cached due count so the '
            'dashboard badge stops showing the pre-review value',
      );
    });

    testWidgets('shows a completion summary after the last card', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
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

    testWidgets(
      'the card semantics announce front and back exactly once each',
      (tester) async {
        final handle = tester.ensureSemantics();
        final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
        await repo.create(
          _card(id: 'fc1', front: 'Capital of France?', back: 'Paris'),
        );

        await tester.pumpWidget(_buildApp(repo));
        await tester.pumpAndSettle();

        // A screen reader reads the whole subtree, not just the node label:
        // collect every label the card exposes, in traversal order.
        String cardSpokenText() {
          final finder = find.byWidgetPredicate(
            (w) => w is Semantics && w.child is Card,
          );
          expect(finder, findsOneWidget);
          final labels = <String>[];
          void collect(SemanticsNode node) {
            labels.add(node.label);
            node.visitChildren((child) {
              collect(child);
              return true;
            });
          }

          collect(tester.getSemantics(finder));
          return labels.join('\n');
        }

        var spoken = cardSpokenText();
        expect(
          _occurrences(spoken, 'Capital of France?'),
          1,
          reason: 'the unrevealed front must be read once, got: $spoken',
        );

        await tester.tap(find.text('Show answer'));
        await tester.pumpAndSettle();

        spoken = cardSpokenText();
        expect(
          _occurrences(spoken, 'Capital of France?'),
          1,
          reason: 'the revealed front must be read once, got: $spoken',
        );
        expect(
          _occurrences(spoken, 'Paris'),
          1,
          reason: 'the revealed back must be read once, got: $spoken',
        );

        handle.dispose();
      },
    );

    testWidgets('revealing the answer is announced through a live region', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
      await repo.create(
        _card(id: 'fc1', front: 'Capital of France?', back: 'Paris'),
      );

      await tester.pumpWidget(_buildApp(repo));
      await tester.pumpAndSettle();

      final liveRegion = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.liveRegion == true,
      );
      expect(
        liveRegion,
        findsNothing,
        reason: 'nothing new has been shown yet, so nothing must be announced',
      );

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();

      expect(
        liveRegion,
        findsOneWidget,
        reason: 'the revealed answer must be announced to screen readers',
      );
      expect(tester.getSemantics(liveRegion).label, contains('Paris'));

      handle.dispose();
    });

    testWidgets('the watched due count refreshes after a review is saved', (
      tester,
    ) async {
      final repo = _FakeFlashcardRepository(_FakeReviewStateRepository());
      await repo.create(_card(id: 'fc1', front: 'Front', back: 'Back'));

      await tester.pumpWidget(_buildHostApp(repo));
      await tester.pumpAndSettle();
      expect(find.text('due:1'), findsOneWidget);
      final getAllCallsBeforeReview = repo.getAllCalls;

      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(
        repo.getAllCalls,
        greaterThan(getAllCallsBeforeReview),
        reason: 'a saved review must invalidate the cached due count',
      );
      expect(
        find.text('due:0'),
        findsOneWidget,
        reason: 'the reviewed card is no longer due',
      );
    });
  });
}
