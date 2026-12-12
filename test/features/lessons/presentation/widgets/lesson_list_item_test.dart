import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_list_item.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  Lesson createLesson({
    String id = 'lesson-1',
    int blockCount = 3,
    GeneratedBy generatedBy = GeneratedBy.manual,
    ValidationStatus validationStatus = ValidationStatus.pending,
  }) {
    return Lesson(
      id: id,
      subjectId: 'subj-1',
      title: 'Algebra Basics',
      topicId: 'topic-1',
      blocks: List.generate(
        blockCount,
        (i) => LessonBlock(
          id: 'block-$i',
          subjectId: 'subj-1',
          lessonId: id,
          type: LessonBlockType.text,
          content: 'Content $i',
        ),
      ),
      generatedBy: generatedBy,
      validationStatus: validationStatus,
      createdAt: DateTime.now(),
    );
  }

  Widget buildApp(Widget widget) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: widget),
    );
  }

  group('LessonListItem', () {
    testWidgets('renders lesson title and block count', (tester) async {
      final lesson = createLesson(blockCount: 5);
      await tester.pumpWidget(buildApp(
        LessonListItem(lesson: lesson, topicTitle: 'Topic 1'),
      ));

      expect(find.text('Algebra Basics'), findsOneWidget);
      expect(find.text('5 blocks'), findsOneWidget);
    });

    testWidgets('shows a navigation chevron', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(lesson: createLesson(), topicTitle: 'Topic 1'),
      ));

      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('calls onTap when tapped', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(buildApp(
        LessonListItem(
          lesson: createLesson(),
          topicTitle: 'Topic 1',
          onTap: () => tapped = true,
        ),
      ));

      await tester.tap(find.byType(ListTile));
      expect(tapped, isTrue);
    });

    testWidgets('shows completed status icon and chip', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(
          lesson: createLesson(),
          topicTitle: 'Topic 1',
          status: LessonStatusDisplay.completed,
        ),
      ));

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('shows inProgress status icon and chip', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(
          lesson: createLesson(),
          topicTitle: 'Topic 1',
          status: LessonStatusDisplay.inProgress,
        ),
      ));

      expect(find.byIcon(Icons.play_circle_filled), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
    });

    testWidgets('shows notStarted status icon', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(
          lesson: createLesson(),
          topicTitle: 'Topic 1',
          status: LessonStatusDisplay.notStarted,
        ),
      ));

      expect(find.byIcon(Icons.book), findsOneWidget);
      expect(find.text('Not Started'), findsOneWidget);
    });

    testWidgets('defaults to book icon when status is null', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(lesson: createLesson(), topicTitle: 'Topic 1'),
      ));

      expect(find.byIcon(Icons.book), findsOneWidget);
    });

    testWidgets('shows needs-review chip for unapproved AI lesson', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(
          lesson: createLesson(generatedBy: GeneratedBy.ai),
          topicTitle: 'Topic 1',
        ),
      ));

      expect(find.text('Needs review'), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    });

    testWidgets('hides needs-review chip for approved AI lesson', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(
          lesson: createLesson(
            generatedBy: GeneratedBy.ai,
            validationStatus: ValidationStatus.approved,
          ),
          topicTitle: 'Topic 1',
        ),
      ));

      expect(find.text('Needs review'), findsNothing);
    });

    testWidgets('hides needs-review chip for manual lesson', (tester) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(
          lesson: createLesson(generatedBy: GeneratedBy.manual),
          topicTitle: 'Topic 1',
        ),
      ));

      expect(find.text('Needs review'), findsNothing);
    });

    testWidgets('renders with custom card theme margin', (tester) async {
      final lesson = createLesson(blockCount: 3);
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Theme(
            data: ThemeData().copyWith(
              cardTheme: const CardThemeData(
                margin: EdgeInsets.only(bottom: 24, left: 8, right: 8, top: 4),
              ),
            ),
            child: LessonListItem(
              lesson: lesson,
              topicTitle: 'Topic 1',
            ),
          ),
        ),
      ));

      expect(find.text('Algebra Basics'), findsOneWidget);
      expect(find.text('3 blocks'), findsOneWidget);
    });

    testWidgets('renders single block count correctly', (tester) async {
      final lesson = createLesson(blockCount: 1);
      await tester.pumpWidget(buildApp(
        LessonListItem(lesson: lesson, topicTitle: 'Topic 1'),
      ));

      expect(find.text('1 block'), findsOneWidget);
    });

    testWidgets('renders zero block count correctly', (tester) async {
      final lesson = createLesson(blockCount: 0);
      await tester.pumpWidget(buildApp(
        LessonListItem(lesson: lesson, topicTitle: 'Topic 1'),
      ));

      expect(find.text('0 blocks'), findsOneWidget);
    });
  });
}
