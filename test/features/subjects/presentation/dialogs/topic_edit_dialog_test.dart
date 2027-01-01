import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/subjects/presentation/dialogs/topic_edit_dialog.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  group('TopicEditDialog', () {
    final existingTopics = [
      Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Algebra basics',
        syllabusText: 'Algebra syllabus',
      ),
      Topic(
        id: 't-2',
        subjectId: 'sub-1',
        title: 'Geometry',
        description: 'Shapes',
        syllabusText: 'Geometry syllabus',
      ),
    ];

    Widget buildTestApp(Widget dialog) {
      return MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () => showDialog(context: context, builder: (_) => dialog),
            child: const Text('Open'),
          );
        })),
      );
    }

    testWidgets('displays title field', (tester) async {
      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Add Topic'), findsOneWidget);
      expect(find.byType(TextField), findsAtLeastNWidgets(3));
    });

    testWidgets('title, description and syllabus text fields accept input',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'New Topic Title');
      await tester.enterText(textFields.at(1), 'New Description');
      await tester.enterText(textFields.at(2), 'New Syllabus');
      await tester.pumpAndSettle();

      expect(find.text('New Topic Title'), findsOneWidget);
      expect(find.text('New Description'), findsOneWidget);
      expect(find.text('New Syllabus'), findsOneWidget);
    });

    testWidgets('save with empty title shows the required message, keeps the '
        'dialog open and clears it once filled in', (tester) async {
      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final saveButton = find.widgetWithText(ElevatedButton, 'Save');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(find.byType(TopicEditDialog), findsOneWidget);
      // The localized validator message is visible instead of the tap
      // being silently ignored (#2599).
      expect(find.text('Required field'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'A');
      await tester.pumpAndSettle();
      expect(find.text('Required field'), findsNothing);
    });

    testWidgets('save returns Topic via Navigator.pop', (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.title, 'New Topic');
    });

    testWidgets('cancel pops without result', (tester) async {
      Topic? result = Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Placeholder',
        description: '',
        syllabusText: '',
      );
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(result, isNull);
    });

    testWidgets('edit mode pre-fills existing topic data', (tester) async {
      final existingTopic = Topic(
        id: 't-3',
        subjectId: 'sub-1',
        title: 'Trigonometry',
        description: 'Angles and functions',
        syllabusText: 'Trig syllabus',
      );

      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Edit Topic',
          topic: existingTopic,
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Topic'), findsOneWidget);
      expect(find.text('Trigonometry'), findsOneWidget);
      expect(find.text('Angles and functions'), findsOneWidget);
      expect(find.text('Trig syllabus'), findsOneWidget);
    });

    testWidgets('parent topic dropdown is shown when other topics exist',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Parent Topic'), findsOneWidget);

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();

      expect(find.text('None (Root Topic)'), findsOneWidget);
    });

    testWidgets('parent topic dropdown filters correctly', (tester) async {
      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
    });

    testWidgets('edit mode displays sort order value', (tester) async {
      final existingTopic = Topic(
        id: 't-3',
        subjectId: 'sub-1',
        title: 'Trigonometry',
        description: 'Angles',
        syllabusText: 'Trig syllabus',
        sortOrder: 5,
      );

      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Edit Topic',
          topic: existingTopic,
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Sort Order'), findsOneWidget);
      expect(find.textContaining('5'), findsOneWidget);
    });

    testWidgets('edit mode preserves topic id on save', (tester) async {
      Topic? result;
      final existingTopic = Topic(
        id: 't-3',
        subjectId: 'sub-1',
        title: 'Trigonometry',
        description: 'Angles',
        syllabusText: 'Trig syllabus',
        parentId: 't-1',
        sortOrder: 3,
      );

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Edit Topic',
                  topic: existingTopic,
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.id, 't-3');
      expect(result!.subjectId, 'sub-1');
      expect(result!.title, 'Trigonometry');
      expect(result!.description, 'Angles');
      expect(result!.syllabusText, 'Trig syllabus');
      expect(result!.parentId, 't-1');
      expect(result!.sortOrder, 3);
    });

    // #2477: the dialog edits fields only - the hierarchy mirror is
    // derived from parentId by TopicRepository.saveWithHierarchy, never
    // persisted from UI code (architect: denormalized-topic-hierarchy).
    testWidgets('edit mode never writes the child mirror', (tester) async {
      Topic? result;
      final existingTopic = Topic(
        id: 't-3',
        subjectId: 'sub-1',
        title: 'Trigonometry',
        description: 'Angles',
        syllabusText: 'Trig syllabus',
        childTopicIds: const ['t-4', 't-5'],
      );

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Edit Topic',
                  topic: existingTopic,
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.childTopicIds, isEmpty);
    });

    testWidgets(
        'dangling parentId falls back to root and saves without assertion',
        (tester) async {
      Topic? result;
      final orphanTopic = Topic(
        id: 't-3',
        subjectId: 'sub-1',
        title: 'Orphan',
        description: 'Parent was deleted',
        syllabusText: 'Orphan syllabus',
        parentId: 'deleted-parent',
        sortOrder: 2,
      );

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Edit Topic',
                  topic: orphanTopic,
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Without the fallback, DropdownButtonFormField asserts because no
      // item matches the dangling value.
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.parentId, isNull);
    });

    testWidgets('parent topic dropdown selection sets parentId on save',
        (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algebra').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.parentId, 't-1');
      expect(result!.title, 'New Topic');
    });

    testWidgets('dropdown hidden when no eligible root topics', (tester) async {
      final childTopics = [
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Basics',
          syllabusText: 'Syllabus',
          parentId: 'root',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Shapes',
          syllabusText: 'Syllabus',
          parentId: 'root',
        ),
      ];

      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: childTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Parent Topic'), findsNothing);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    });

    testWidgets('new topic generates id from IdGenerator', (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: [existingTopics.first],
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Calculus');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.id, startsWith('topic_'));
    });

    testWidgets('new topic carries the passed subjectId and null parentId',
        (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  subjectId: 'sub-99',
                  existingTopics: [existingTopics.first],
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Calculus');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      // #2353: a topic created from a subject must carry that
      // subject's id, otherwise subject-scoped queries hide it.
      expect(result!.subjectId, 'sub-99');
      expect(result!.parentId, isNull);
    });

    testWidgets('new topic defaults to empty subjectId when none provided',
        (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: [existingTopics.first],
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Calculus');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.subjectId, '');
      expect(result!.parentId, isNull);
    });

    testWidgets('new topic sort order defaults to existingTopics length',
        (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Calculus');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.sortOrder, existingTopics.length);
    });

    testWidgets('sort order not shown for new topics', (tester) async {
      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Sort Order'), findsNothing);
    });

    testWidgets('save with whitespace-only title is blocked', (tester) async {
      await tester.pumpWidget(buildTestApp(
        TopicEditDialog(
          title: 'Add Topic',
          existingTopics: existingTopics,
          existingDependencies: const [],
        ),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final titleField = find.byType(TextField).first;
      await tester.enterText(titleField, '   ');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.byType(TopicEditDialog), findsOneWidget);
      expect(find.text('Required field'), findsOneWidget);
    });

    testWidgets('selecting root topic in dropdown sets null parentId on save',
        (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('None (Root Topic)').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.parentId, isNull);
    });

    testWidgets('title with surrounding whitespace is trimmed on save',
        (tester) async {
      Topic? result;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              result = await showDialog<Topic>(
                context: context,
                builder: (_) => TopicEditDialog(
                  title: 'Add Topic',
                  existingTopics: existingTopics,
                  existingDependencies: const [],
                ),
              );
            },
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '  Calculus 101  ');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.title, 'Calculus 101');
    });

    group('parent dropdown cycle prevention (#841)', () {
      List<Topic> hierarchy() => [
            Topic(
              id: 'a',
              subjectId: 'sub-1',
              title: 'RootA',
              description: '',
              syllabusText: '',
            ),
            Topic(
              id: 'b',
              subjectId: 'sub-1',
              title: 'ChildB',
              description: '',
              syllabusText: '',
              parentId: 'a',
            ),
            Topic(
              id: 'c',
              subjectId: 'sub-1',
              title: 'GrandchildC',
              description: '',
              syllabusText: '',
              parentId: 'b',
            ),
            Topic(
              id: 'd',
              subjectId: 'sub-1',
              title: 'OtherRoot',
              description: '',
              syllabusText: '',
            ),
          ];

      testWidgets('descendants and self are not offered as parent',
          (tester) async {
        final topics = hierarchy();
        await tester.pumpWidget(buildTestApp(
          TopicEditDialog(
            title: 'Edit Topic',
            topic: topics.first,
            existingTopics: topics,
            existingDependencies: const [],
          ),
        ));

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        final dropdown = tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>).first,
        );
        final offeredIds =
            dropdown.items!.map((item) => item.value).toSet();
        expect(offeredIds, contains('d'),
            reason: 'an unrelated root must remain selectable');
        expect(offeredIds, isNot(contains('a')),
            reason: 'a topic must not be offered as its own parent');
        expect(offeredIds, isNot(contains('b')),
            reason: 'a direct child must not be offered: selecting it '
                'would create an a<->b parent cycle');
        expect(offeredIds, isNot(contains('c')),
            reason: 'a grandchild must not be offered either');

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        expect(find.text('ChildB'), findsNothing);
        expect(find.text('GrandchildC'), findsNothing);
        expect(find.text('OtherRoot'), findsWidgets);
      });

      testWidgets('saving with another root as parent stays acyclic',
          (tester) async {
        Topic? result;
        final topics = hierarchy();
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(builder: (context) {
            return ElevatedButton(
              onPressed: () async {
                result = await showDialog<Topic>(
                  context: context,
                  builder: (_) => TopicEditDialog(
                    title: 'Edit Topic',
                    topic: topics.first,
                    existingTopics: topics,
                    existingDependencies: const [],
                  ),
                );
              },
              child: const Text('Open'),
            );
          }),
        ));

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OtherRoot').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.parentId, 'd');
        // Walk the resulting parent chain: it must terminate at a root
        // without revisiting a node (no cycle).
        final byId = {for (final t in topics) t.id: t};
        final visited = <String>{};
        String? cursor = result!.id;
        while (cursor != null && cursor.isNotEmpty) {
          expect(visited.add(cursor), isTrue,
              reason: 'parent chain revisits $cursor: cycle created');
          cursor = cursor == result!.id
              ? result!.parentId
              : byId[cursor]?.parentId;
        }
      });

      testWidgets(
          'a pre-existing cyclic parent value is dropped on open',
          (tester) async {
        Topic? result;
        final topics = hierarchy();
        // Corrupt stored data: root A already points at its own child B.
        final corruptA = Topic(
          id: 'a',
          subjectId: 'sub-1',
          title: 'RootA',
          description: '',
          syllabusText: '',
          parentId: 'b',
        );
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(builder: (context) {
            return ElevatedButton(
              onPressed: () async {
                result = await showDialog<Topic>(
                  context: context,
                  builder: (_) => TopicEditDialog(
                    title: 'Edit Topic',
                    topic: corruptA,
                    existingTopics: topics,
                    existingDependencies: const [],
                  ),
                );
              },
              child: const Text('Open'),
            );
          }),
        ));

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.parentId, isNull,
            reason: 'the cyclic parent (its own descendant) must be '
                'sanitized instead of being saved back');
      });

      testWidgets(
          'childTopicIds-only links are walked for the edited topic and existing topics',
          (tester) async {
        // The edited topic and an existing topic both carry hierarchy links
        // ONLY in `childTopicIds` (not mirrored in `parentId`), so the BFS
        // must follow both link directions to see the descendants.
        final edited = Topic(
          id: 'a',
          subjectId: 'sub-1',
          title: 'RootA',
          description: '',
          syllabusText: '',
          childTopicIds: const ['e'],
        );
        final linkedChild = Topic(
          id: 'e',
          subjectId: 'sub-1',
          title: 'LinkedE',
          description: '',
          syllabusText: '',
          parentId: 'a',
          childTopicIds: const ['f'],
        );
        final grandchild = Topic(
          id: 'f',
          subjectId: 'sub-1',
          title: 'LinkedF',
          description: '',
          syllabusText: '',
        );
        final otherRoot = Topic(
          id: 'z',
          subjectId: 'sub-1',
          title: 'OtherRoot',
          description: '',
          syllabusText: '',
        );
        final topics = [edited, linkedChild, grandchild, otherRoot];

        await tester.pumpWidget(buildTestApp(
          TopicEditDialog(
            title: 'Edit Topic',
            topic: edited,
            existingTopics: topics,
            existingDependencies: const [],
          ),
        ));

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        final dropdown = tester.widget<DropdownButton<String>>(
          find.byType(DropdownButton<String>).first,
        );
        final offeredIds = dropdown.items!.map((item) => item.value).toSet();
        expect(offeredIds, contains('z'),
            reason: 'an unrelated root must remain selectable');
        expect(offeredIds, isNot(contains('e')),
            reason: 'a child linked only via the edited topic childTopicIds '
                'must not be offered');
        expect(offeredIds, isNot(contains('f')),
            reason: 'a grandchild linked only via another topic childTopicIds '
                'must not be offered');
      });
    });
  });
}
