import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/quickguide/presentation/widgets/mode_navigation_widget.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeTopicRepository extends TopicRepository {
  final Result<List<Topic>> result;

  _FakeTopicRepository(this.result);

  @override
  Future<Result<List<Topic>>> getAll() async => result;
}

Subject _subject({
  String id = 'subject-1',
  List<String> topicIds = const ['topic-1'],
}) {
  return Subject(
    id: id,
    name: 'Mathematics',
    topicIds: topicIds,
    createdAt: DateTime(2026, 1, 1),
  );
}

Topic _topic({
  String id = 'topic-1',
  String subjectId = 'subject-1',
  String title = 'Algebra',
}) {
  return Topic(
    id: id,
    subjectId: subjectId,
    title: title,
    description: '',
    syllabusText: '',
  );
}

Route<dynamic> _onGenerateRoute(RouteSettings settings) {
  Widget screen;
  switch (settings.name) {
    case AppRoutes.tutor:
      final args = settings.arguments as TutorArgs;
      screen = Scaffold(
        body: Center(
          child: Text('Tutor Screen: ${args.topicId} (${args.topicTitle})'),
        ),
      );
      break;
    case AppRoutes.practiceSession:
      final args = settings.arguments as PracticeSessionArgs;
      screen = Scaffold(
        body: Center(child: Text('Practice Screen: ${args.subjectId}')),
      );
      break;
    case AppRoutes.topicList:
      screen = const Scaffold(body: Center(child: Text('Lessons Screen')));
      break;
    case AppRoutes.mentor:
      screen = const Scaffold(body: Center(child: Text('Mentor Screen')));
      break;
    case AppRoutes.planner:
      screen = const Scaffold(body: Center(child: Text('Planner Screen')));
      break;
    case AppRoutes.focusMode:
      screen = const Scaffold(body: Center(child: Text('Focus Screen')));
      break;
    default:
      screen = const Scaffold(body: Center(child: Text('Unknown Route')));
      break;
  }
  return MaterialPageRoute(settings: settings, builder: (_) => screen);
}

Widget _buildTestApp({
  List<Subject> subjects = const [],
  Result<List<Topic>>? topics,
}) {
  return ProviderScope(
    overrides: [
      subjectListProvider.overrideWith((ref) async => subjects),
      topicRepositoryProvider.overrideWithValue(
        _FakeTopicRepository(topics ?? Result.success(const <Topic>[])),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      onGenerateRoute: _onGenerateRoute,
      home: const Scaffold(
        body: SingleChildScrollView(
          child: ModeNavigationWidget(),
        ),
      ),
    ),
  );
}

Future<void> _pumpModeNavigation(
  WidgetTester tester, {
  List<Subject> subjects = const [],
  Result<List<Topic>>? topics,
}) async {
  await tester.pumpWidget(_buildTestApp(subjects: subjects, topics: topics));
  await tester.pumpAndSettle();
}

const _modeTitles = [
  'AI Tutor',
  'Practice',
  'Lessons',
  'Mentor',
  'Study Planner',
  'Focus',
];

/// Taps a mode card, scrolling the horizontal strip first so the card is
/// hittable regardless of the test viewport width.
Future<void> _tapMode(WidgetTester tester, String title) async {
  final finder = find.text(title);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('ModeNavigationWidget', () {
    testWidgets('renders the title and every study mode card', (tester) async {
      await _pumpModeNavigation(tester);

      expect(find.text('Choose a study mode'), findsOneWidget);
      for (final title in _modeTitles) {
        expect(find.text(title), findsOneWidget, reason: '$title card missing');
      }
      expect(find.byType(Card), findsNWidgets(6));
    });

    testWidgets('renders a subtitle for every card', (tester) async {
      await _pumpModeNavigation(tester);

      expect(
        find.text('Interactive conversational lessons'),
        findsOneWidget,
      );
      expect(find.text('Adaptive question practice'), findsOneWidget);
      expect(find.text('Guided lessons by topic'), findsOneWidget);
      expect(
        find.text('Personal study assistant & planner'),
        findsOneWidget,
      );
      expect(find.text('Plan and schedule study'), findsOneWidget);
      expect(find.text('Timed focus sessions'), findsOneWidget);
    });

    testWidgets('renders the expected icon for every card', (tester) async {
      await _pumpModeNavigation(tester);

      expect(find.byIcon(Icons.smart_toy), findsOneWidget);
      expect(find.byIcon(Icons.quiz), findsOneWidget);
      expect(find.byIcon(Icons.menu_book), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
      expect(find.byIcon(Icons.event_note), findsOneWidget);
      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
    });

    testWidgets('Mentor card navigates to /mentor', (tester) async {
      await _pumpModeNavigation(tester);

      await _tapMode(tester, 'Mentor');

      expect(find.text('Mentor Screen'), findsOneWidget);
    });

    testWidgets('Planner card navigates to /planner', (tester) async {
      await _pumpModeNavigation(tester);

      await _tapMode(tester, 'Study Planner');

      expect(find.text('Planner Screen'), findsOneWidget);
    });

    testWidgets('Focus card navigates to /focus-mode', (tester) async {
      await _pumpModeNavigation(tester);

      await _tapMode(tester, 'Focus');

      expect(find.text('Focus Screen'), findsOneWidget);
    });

    testWidgets('Lessons card navigates to /topic-list', (tester) async {
      await _pumpModeNavigation(tester);

      await _tapMode(tester, 'Lessons');

      expect(find.text('Lessons Screen'), findsOneWidget);
    });

    testWidgets('Practice card navigates to the practice session of the first subject',
        (tester) async {
      await _pumpModeNavigation(tester, subjects: [_subject(id: 'subject-42')]);

      await _tapMode(tester, 'Practice');

      expect(find.text('Practice Screen: subject-42'), findsOneWidget);
    });

    testWidgets('Practice card explains the missing subject instead of navigating',
        (tester) async {
      await _pumpModeNavigation(tester);

      await _tapMode(tester, 'Practice');

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.textContaining('Please create a subject and study plan first'),
        findsOneWidget,
      );
    });

    testWidgets('AI Tutor card navigates to /tutor when a subject and topic exist',
        (tester) async {
      await _pumpModeNavigation(
        tester,
        subjects: [_subject(topicIds: ['topic-7'])],
        topics: Result.success([_topic(id: 'topic-7', title: 'Fractions')]),
      );

      await _tapMode(tester, 'AI Tutor');

      expect(
        find.text('Tutor Screen: topic-7 (Fractions)'),
        findsOneWidget,
      );
    });

    testWidgets('AI Tutor card shows the needs-subject dialog without any subject',
        (tester) async {
      await _pumpModeNavigation(tester);

      await _tapMode(tester, 'AI Tutor');

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.textContaining('Please create a subject and study plan first'),
        findsOneWidget,
      );
    });

    testWidgets('AI Tutor card shows the needs-subject dialog when the subject has no topic',
        (tester) async {
      await _pumpModeNavigation(
        tester,
        subjects: [_subject(topicIds: const [])],
        topics: Result.success(const <Topic>[]),
      );

      await _tapMode(tester, 'AI Tutor');

      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('AI Tutor card shows the needs-subject dialog when topics fail to load',
        (tester) async {
      await _pumpModeNavigation(
        tester,
        subjects: [_subject()],
        topics: Result.failure('disk error'),
      );

      await _tapMode(tester, 'AI Tutor');

      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('needs-subject dialog dismisses on OK tap', (tester) async {
      await _pumpModeNavigation(tester);

      await _tapMode(tester, 'AI Tutor');
      expect(find.byType(AlertDialog), findsOneWidget);

      await _tapMode(tester, 'OK');

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('every card exposes a button semantics label', (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      // Wide enough that no card is clipped out of the strip.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1400, 900);

      await _pumpModeNavigation(tester);

      final labels = [
        'AI Tutor: Interactive conversational lessons',
        'Practice: Adaptive question practice',
        'Lessons: Guided lessons by topic',
        'Mentor: Personal study assistant & planner',
        'Study Planner: Plan and schedule study',
        'Focus: Timed focus sessions',
      ];
      for (final label in labels) {
        final finder = find.bySemanticsLabel(label);
        expect(finder, findsOneWidget, reason: 'missing semantics for $label');
        final node = tester.getSemantics(finder);
        expect(node.flagsCollection.isButton, isTrue);
      }
    });

    testWidgets('cards have InkWell tap targets and flat Card chrome',
        (tester) async {
      await _pumpModeNavigation(tester);

      expect(find.byType(InkWell), findsAtLeastNWidgets(6));
      final cards = find.byType(Card);
      expect(cards, findsNWidgets(6));
      for (final card in cards.evaluate()) {
        final cardWidget = card.widget as Card;
        expect(cardWidget.elevation, 0.0);
        final shape = cardWidget.shape as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(12));
      }
    });

    testWidgets('has FocusTraversalGroup for keyboard navigation',
        (tester) async {
      await _pumpModeNavigation(tester);

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });

    testWidgets('mode card is one node with label and tap action (#1368)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final finder = find.bySemanticsLabel(
        'AI Tutor: Interactive conversational lessons',
      );
      expect(finder, findsOneWidget);
      final node = tester.getSemantics(finder);
      expect(node.label, 'AI Tutor: Interactive conversational lessons');
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      // No duplicate unlabeled tappable node: collect every node exposing a
      // tap action and require each of them to be labeled.
      final tapNodes = <SemanticsNode>[];
      void visit(SemanticsNode n) {
        if (n.getSemanticsData().hasAction(SemanticsAction.tap)) tapNodes.add(n);
        n.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
      expect(tapNodes, hasLength(6));
      expect(tapNodes.every((n) => n.label.isNotEmpty), isTrue);
      handle.dispose();
    });

    testWidgets('icons and text are wrapped in ExcludeSemantics',
        (tester) async {
      await _pumpModeNavigation(tester);

      expect(find.byType(ExcludeSemantics), findsAtLeastNWidgets(12));
    });

    testWidgets('Container uses the surfaceContainerLow decoration',
        (tester) async {
      await _pumpModeNavigation(tester);

      final containerFinder = find.byType(Container).first;
      final container = tester.widget<Container>(containerFinder);
      expect(container.decoration, isA<BoxDecoration>());
      final decoration = container.decoration as BoxDecoration;
      final context = tester.element(containerFinder);
      expect(
        decoration.color,
        Theme.of(context).colorScheme.surfaceContainerLow,
      );
      expect(decoration.border, isNotNull);
    });

    testWidgets('lays cards out in a horizontally scrollable strip on xs',
        (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(360, 800);

      await _pumpModeNavigation(tester);

      expect(find.text('Choose a study mode'), findsOneWidget);
      for (final title in _modeTitles) {
        expect(find.text(title), findsOneWidget);
      }

      final cards = find.byType(Card);
      expect(cards, findsNWidgets(6));
      final first = tester.getTopLeft(cards.at(0));
      for (var i = 1; i < 6; i++) {
        final position = tester.getTopLeft(cards.at(i));
        expect(
          position.dy,
          closeTo(first.dy, 1),
          reason: 'card $i shares the single strip row',
        );
        expect(position.dx, greaterThan(first.dx));
      }

      final horizontalScrollView = find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      );
      expect(
        horizontalScrollView,
        findsOneWidget,
        reason: 'the mode strip scrolls horizontally instead of overflowing',
      );
    });
  });
}
