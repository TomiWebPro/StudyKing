import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/lessons/presentation/topic_list_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/routes/app_router.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeTopicRepository extends TopicRepository {
  final List<Topic> _topics;
  bool shouldThrow = false;
  bool shouldFail = false;
  int getAllCallCount = 0;

  _FakeTopicRepository({List<Topic>? topics}) : _topics = topics ?? [];

  @override
  Future<Result<List<Topic>>> getAll() async {
    getAllCallCount++;
    if (shouldThrow) throw Exception('Simulated DB error');
    if (shouldFail) return Result.failure('Simulated read failure');
    return Result.success(_topics);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Topic?>> get(String id) async => Result.success(null);
}

Widget _buildTestApp({
  TopicRepository? topicRepo,
  List<Topic>? topics,
  bool shouldThrow = false,
  bool shouldFail = false,
  TestNavigatorObserver? navigatorObserver,
  bool standalone = false,
}) {
  final repo = topicRepo ?? _FakeTopicRepository(topics: topics);
  if (repo is _FakeTopicRepository) {
    // Only apply the requested failure mode: an explicitly passed repo keeps
    // the flags its test already set (a false default must not clear them).
    if (shouldThrow) repo.shouldThrow = true;
    if (shouldFail) repo.shouldFail = true;
  }
  return ProviderScope(
    overrides: [
      topicRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: standalone
          ? const TopicListScreen()
          : const Scaffold(body: TopicListScreen()),
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.lessonList) {
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Lesson List')),
          );
        }
        if (settings.name == AppRoutes.subjectSelection) {
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Subject Selection')),
          );
        }
        return null;
      },
    ),
  );
}

void main() {
  group('TopicListScreen', () {
    testWidgets('shows loading indicator initially', (tester) async {
      await tester.pumpWidget(_buildTestApp());

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('displays topics when loaded', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: [
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: 'Algebra basics', syllabusText: ''),
        Topic(id: 't2', subjectId: 's1', title: 'Geometry', description: 'Shapes and angles', syllabusText: ''),
      ]));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
      expect(find.text('Algebra basics'), findsOneWidget);
      expect(find.text('Shapes and angles'), findsOneWidget);
    });

    testWidgets('standalone loaded state keeps exactly one AppBar (#2813)', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        standalone: true,
        topics: [
          Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: 'Algebra basics', syllabusText: ''),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Topics'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('standalone empty state keeps exactly one AppBar (#2813)', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: [], standalone: true));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('Topics'), findsOneWidget);
      expect(find.text('No topics yet - add some!'), findsOneWidget);
    });

    testWidgets('shows empty state when no topics', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: []));
      await tester.pumpAndSettle();

      expect(find.text('No topics yet - add some!'), findsOneWidget);
    });

    testWidgets('shows error with retry, not empty state, when read fails',
        (tester) async {
      final repo = _FakeTopicRepository(topics: [
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]);
      repo.shouldFail = true;
      await tester.pumpWidget(_buildTestApp(topicRepo: repo));
      await tester.pumpAndSettle();

      // A failed read is an error, never the "No topics yet" empty state.
      expect(find.text('Could not load topics.'), findsOneWidget);
      expect(find.text('No topics yet - add some!'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);

      repo.shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(repo.getAllCallCount, 2);
      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('displays folder and chevron icons for each topic', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: [
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.folder), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('shows error state with retry when load throws', (tester) async {
      await tester.pumpWidget(_buildTestApp(shouldThrow: true));
      await tester.pumpAndSettle();

      expect(find.text('Could not load topics.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No topics yet - add some!'), findsNothing);
    });

    testWidgets('repository failure renders error with retry, not the empty state',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(shouldFail: true));
      await tester.pumpAndSettle();

      expect(find.text('Could not load topics.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No topics yet - add some!'), findsNothing);
      expect(find.text('Add Topic'), findsNothing);
    });

    testWidgets('retry callback reloads topics', (tester) async {
      final repo = _FakeTopicRepository(topics: [
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: 'Algebra basics', syllabusText: ''),
      ]);
      repo.shouldThrow = true;
      await tester.pumpWidget(_buildTestApp(
        topicRepo: repo,
        shouldThrow: true,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Could not load topics.'), findsOneWidget);
      expect(repo.getAllCallCount, 1);

      repo.shouldThrow = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(repo.getAllCallCount, 2);
      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('navigates to lesson list on topic tap', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: [
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
      ]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algebra'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Lesson List'), findsOneWidget);
    });

    testWidgets('topic tap pushes correct route via NavigatorObserver', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        topics: [
          Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: '', syllabusText: ''),
        ],
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algebra'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/lesson-list'),
        isTrue,
      );
    });

    testWidgets('applies semantics labels on topic items', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: [
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: 'Algebra basics', syllabusText: ''),
      ]));
      await tester.pumpAndSettle();

      // lib now uses l10n.topicTitleLabel/topicDescriptionLabel: "Topic Title: Algebra, Topic Description: Algebra basics"
      final semantics = find.bySemanticsLabel(RegExp(r'Topic Title: Algebra.*Topic Description: Algebra basics'));
      expect(semantics, findsOneWidget);
    });

    testWidgets('uses default database repository when none injected', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: [
        Topic(id: 't1', subjectId: 's1', title: 'Algebra', description: 'Algebra basics', syllabusText: ''),
      ]));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('empty state shows Add Topic button', (tester) async {
      await tester.pumpWidget(_buildTestApp(topics: []));
      await tester.pumpAndSettle();

      expect(find.text('Add Topic'), findsOneWidget);
    });

    testWidgets('Add Topic navigates to subject selection', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        topics: [],
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add Topic'));
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/subject-selection'),
        isTrue,
      );
    });
  });
}
