import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import '../../../../helpers/visual_goldens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/widgets/status_badge.dart';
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

  setUpAll(loadScreenshotFonts);
  testWidgets('icons follow the first line at every scale', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [phone, desktop]) {
      tester.view.physicalSize = size;
      for (final scale in [1.0, 1.5, 2.0]) {
        await tester.pumpWidget(
          visualApp(
            LessonListItem(lesson: createLesson(), topicTitle: 'Math'),
            const Locale('en'),
            ThemeMode.light,
            scale,
          ),
        );
        final title = tester.getRect(find.text('Algebra Basics'));
        final lineCenter = title.top + 17 * 1.35 * scale / 2;
        for (final icon in [Icons.book, Icons.chevron_right]) {
          expect(
            tester.getCenter(find.byIcon(icon)).dy,
            closeTo(lineCenter, 2),
          );
        }
      }
    }
  });

  testWidgets('unavailable pills stay on one line in both locales', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    for (final scale in [1.0, 1.5, 2.0]) {
      final heights = <double>{};
      for (final locale in visualLocales) {
        await tester.pumpWidget(
          visualApp(
            LessonListItem(
              lesson: createLesson(blockCount: 0),
              topicTitle: 'Math',
            ),
            locale,
            ThemeMode.light,
            scale,
          ),
        );
        await tester.pumpAndSettle();
        final badge = find.text(
          lookupAppLocalizations(locale).lessonUnavailable,
        );
        expect(tester.getSize(badge).height, lessThan(16 * scale));
        heights.add(tester.getSize(find.byType(ListTile)).height);
      }
      expect(heights, hasLength(1));
    }
  });

  testWidgets('meta line and every badge share the title left edge', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    final cases = <(Lesson, LessonStatusDisplay?, String Function(AppLocalizations))>[
      (
        createLesson(blockCount: 12, generatedBy: GeneratedBy.ai),
        LessonStatusDisplay.completed,
        (l10n) => l10n.completed,
      ),
      (createLesson(blockCount: 0), null, (l10n) => l10n.lessonUnavailable),
    ];
    for (final (lesson, status, badgeLabel) in cases) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        for (final scale in [1.0, 1.5, 2.0]) {
          for (final locale in visualLocales) {
            await tester.pumpWidget(
              visualApp(
                LessonListItem(
                  lesson: lesson,
                  topicTitle: 'Math',
                  status: status,
                ),
                locale,
                mode,
                scale,
              ),
            );
            await tester.pumpAndSettle();
            final l10n = lookupAppLocalizations(locale);
            final reason =
                '${lesson.blocks.length} blocks, $locale, $mode, $scale';
            final titleLeft = tester
                .getTopLeft(find.text('Algebra Basics'))
                .dx;
            final empty = lesson.blocks.isEmpty;
            final blockText = find.text(
              l10n.blocksCount(lesson.blocks.length),
            );
            // An empty lesson only says it is unavailable (#4287).
            expect(blockText, empty ? findsNothing : findsOneWidget);
            if (!empty) {
              expect(
                tester.getTopLeft(blockText).dx,
                titleLeft,
                reason: 'block count indent: $reason',
              );
            }
            final badge = find.widgetWithText(
              StatusBadge,
              badgeLabel(l10n),
            );
            expect(badge, findsOneWidget);
            final badgeRect = tester.getRect(badge);
            final badgeLeft = badgeRect.topLeft;
            expect(
              badgeLeft.dx,
              greaterThanOrEqualTo(titleLeft),
              reason: 'badge starts left of the meta line: $reason',
            );
            final sameRun =
                !empty &&
                (badgeRect.center.dy - tester.getRect(blockText).center.dy)
                        .abs() <
                    1;
            if (!sameRun) {
              expect(
                badgeLeft.dx,
                titleLeft,
                reason: 'wrapped badge run indent: $reason',
              );
            }
            expect(
              tester.getSize(find.text(badgeLabel(l10n))).height,
              lessThan(16 * scale),
              reason: 'badge label wraps inside its pill: $reason',
            );
          }
        }
      }
    }
  });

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

    testWidgets('block count meta renders as a caption below the title', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = phone;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        visualApp(
          LessonListItem(lesson: createLesson(), topicTitle: 'Topic 1'),
          const Locale('en'),
          ThemeMode.light,
          1,
        ),
      );

      final title = tester.widget<Text>(find.text('Algebra Basics'));
      final meta = tester.widget<Text>(find.text('3 blocks'));
      final theme = Theme.of(tester.element(find.byType(LessonListItem)));
      // Caption role (#226): labelMedium, not a bold label.
      expect(meta.style?.fontSize, theme.textTheme.labelMedium?.fontSize);
      expect(meta.style?.fontWeight, theme.textTheme.labelMedium?.fontWeight);
      // Hierarchy title > meta: smaller and lighter than the lesson title.
      expect(meta.style!.fontSize, lessThan(title.style!.fontSize!));
      expect(
        meta.style!.fontWeight!.value,
        lessThan(title.style!.fontWeight!.value),
      );
      // Muted ink, distinct from the title's onSurface.
      expect(meta.style?.color, theme.colorScheme.onSurfaceVariant);
      expect(meta.style?.color, isNot(title.style?.color));
    });

    testWidgets('unavailable row keeps muted meta and title ink', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp(
        LessonListItem(lesson: createLesson(blockCount: 0), topicTitle: 'Topic 1'),
      ));

      final theme = Theme.of(tester.element(find.byType(LessonListItem)));
      final meta = tester.widget<Text>(find.text('No content yet'));
      final title = tester.widget<Text>(find.text('Algebra Basics'));
      expect(meta.style?.color, theme.colorScheme.onSurfaceVariant);
      expect(title.style?.color, theme.colorScheme.onSurfaceVariant);
    });

    testWidgets('an empty lesson shows no block count (#4287)', (tester) async {
      final lesson = createLesson(blockCount: 0);
      await tester.pumpWidget(buildApp(
        LessonListItem(lesson: lesson, topicTitle: 'Topic 1'),
      ));

      expect(find.text('0 blocks'), findsNothing);
    });
  });
}
