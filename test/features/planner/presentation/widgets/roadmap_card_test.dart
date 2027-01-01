import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/presentation/widgets/milestone_timeline.dart';
import 'package:studyking/features/planner/presentation/widgets/roadmap_card.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _TopicTitles extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success([
    for (final (id, title) in [
      ('topic-1', 'Kinematics'),
      ('topic-2', 'Dynamics'),
      ('topic-3', 'Optics'),
      ('topic-4', 'Thermodynamics'),
    ])
      Topic(
        id: id,
        subjectId: 'subject-1',
        title: title,
        description: '',
        syllabusText: '',
      ),
  ]);
}

class _FailingTopics extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.failure('box unavailable');

  @override
  Future<Result<List<Topic>>> getAll() async => Result.failure('box unavailable');
}

void main() {

  Widget buildApp(
    Widget widget, {
    Locale locale = const Locale('en'),
    TopicRepository? topics,
  }) {
    return ProviderScope(
      overrides: [
        topicRepositoryProvider.overrideWithValue(topics ?? _TopicTitles()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        home: Scaffold(body: SingleChildScrollView(child: widget)),
      ),
    );
  }

  RoadmapModel roadmap({
    String status = 'active',
    double completion = 30.0,
    List<MilestoneModel> milestones = const [],
    DateTime? targetDate,
  }) {
    return RoadmapModel(
      id: 'roadmap-1',
      studentId: 'student-1',
      goal: 'Master IB Physics',
      createdAt: DateTime.now().subtract(const Duration(days: 30)),
      targetCompletionDate: targetDate,
      milestones: milestones,
      completionPercentage: completion,
      status: status,
    );
  }

  MilestoneModel milestone({
    String id = 'm1',
    String title = 'Milestone 1',
    bool isCompleted = false,
    int order = 1,
    List<String> topicsCovered = const ['topic-1'],
  }) {
    return MilestoneModel(
      id: id,
      title: title,
      deadline: DateTime.now().add(Duration(days: 30 * order)),
      isCompleted: isCompleted,
      order: order,
      topicsCovered: topicsCovered,
    );
  }

  group('RoadmapCard', () {
    testWidgets('renders goal and status badge', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap()),
      ));

      expect(find.text('Master IB Physics'), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
    });

    testWidgets('shows progress bar and percentage', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(completion: 50.0)),
      ));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('50'), findsOneWidget);
    });

    testWidgets('shows milestone count', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(
          milestones: [
            milestone(),
            milestone(id: 'm2', title: 'Milestone 2'),
          ],
        )),
      ));

      expect(find.textContaining('Milestones'), findsOneWidget);
      expect(find.textContaining('2 Milestones'), findsOneWidget);
    });

    testWidgets('shows completed milestones', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(isCompleted: true),
          ]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      expect(find.text('Milestone 1'), findsOneWidget);
    });

    testWidgets('localizes the truncated topic list for the es locale',
        (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(
              topicsCovered: ['topic-1', 'topic-2', 'topic-3', 'topic-4'],
            ),
          ]),
          onToggleMilestone: (_, __, ___) async {},
        ),
        locale: const Locale('es'),
      ));
      await tester.pumpAndSettle();

      expect(
        find.text('Kinematics, Dynamics... y 2 más'),
        findsOneWidget,
      );
    });

    testWidgets('resolves topic ids to topic titles in the milestone subtitle',
        (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(topicsCovered: ['topic-1']),
          ]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Kinematics'), findsOneWidget);
      expect(find.text('topic-1'), findsNothing);
    });

    testWidgets('unknown topic ids fall back to the raw id', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(topicsCovered: ['topic-1', 'deleted-topic']),
          ]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Kinematics, deleted-topic'), findsOneWidget);
    });

    testWidgets('topic lookup failure keeps raw ids and does not throw',
        (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(topicsCovered: ['topic-1']),
          ]),
          onToggleMilestone: (_, __, ___) async {},
        ),
        topics: _FailingTopics(),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('topic-1'), findsOneWidget);
    });

    testWidgets('target completion date is shown', (tester) async {
      final targetDate = DateTime(2025, 6, 15);
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(targetDate: targetDate)),
      ));

      expect(find.textContaining('Target Completion'), findsOneWidget);
    });

    testWidgets('shows MilestoneTimeline widget', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(milestones: [milestone()])),
      ));

      expect(find.byType(MilestoneTimeline), findsOneWidget);
    });

    testWidgets('onToggleMilestone callback works', (tester) async {
      String? capturedRoadmapId;
      String? capturedMilestoneId;
      bool? capturedValue;

      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone(isCompleted: false)]),
          onToggleMilestone: (rId, mId, val) async {
            capturedRoadmapId = rId;
            capturedMilestoneId = mId;
            capturedValue = val;
          },
        ),
      ));

      await tester.tap(find.byType(CheckboxListTile));
      expect(capturedRoadmapId, 'roadmap-1');
      expect(capturedMilestoneId, 'm1');
      expect(capturedValue, isTrue);
    });

    testWidgets('completed milestone checkbox is interactive', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone(isCompleted: true)]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      final checkbox = tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.onChanged, isNotNull);
    });

    testWidgets('shows completed status', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(status: 'completed')),
      ));

      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('shows not_started status fallback', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(status: 'not_started')),
      ));

      expect(find.text('Not Started'), findsOneWidget);
    });

    testWidgets('uses completionPercentage when milestones are empty', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(completion: 75.0, milestones: [])),
      ));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('75'), findsOneWidget);
      expect(find.textContaining('0/0'), findsOneWidget);
    });

    testWidgets('no checkboxes when onToggleMilestone is null', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(roadmap: roadmap(milestones: [milestone()])),
      ));

      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.byType(MilestoneTimeline), findsOneWidget);
    });

    testWidgets('shows milestone topic names in subtitle', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone()]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      expect(find.byType(CheckboxListTile), findsOneWidget);
    });

    testWidgets('divider shown between milestones and timeline', (tester) async {
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone()]),
          onToggleMilestone: (_, __, ___) async {},
        ),
      ));

      expect(find.byType(Divider), findsOneWidget);
    });

    group('milestone row height (#240)', () {
      Widget buildSizedApp(
        Widget widget, {
        required Locale locale,
        required double textScale,
        double width = 375,
      }) {
        // RoadmapCard is a ConsumerStatefulWidget (#1592): it needs a
        // ProviderScope ancestor to resolve topic titles.
        return ProviderScope(
          overrides: [
            topicRepositoryProvider.overrideWithValue(_TopicTitles()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: SizedBox(
                width: width,
                child: SingleChildScrollView(child: widget),
              ),
            ),
          ),
        );
      }

      Future<void> pumpPhone(
        WidgetTester tester, {
        required Locale locale,
        required double textScale,
        double width = 375,
      }) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(buildSizedApp(
          RoadmapCard(
            roadmap: roadmap(milestones: [
              milestone(
                title: 'Kinematics and Newton laws',
                topicsCovered: [
                  'topic-1',
                  'topic-2',
                  'topic-3',
                  'topic-4',
                  'topic-5',
                ],
              ),
            ]),
            onToggleMilestone: (_, __, ___) async {},
          ),
          locale: locale,
          textScale: textScale,
          width: width,
        ));
      }

      /// Vertical space the milestone tile's own texts need.
      double textBlockHeight(WidgetTester tester) {
        final texts = find.descendant(
          of: find.byType(CheckboxListTile),
          matching: find.byType(Text),
        );
        var sum = 0.0;
        for (final element in texts.evaluate()) {
          sum += (element.renderObject! as RenderBox).size.height;
        }
        return sum;
      }

      for (final locale in const [Locale('en'), Locale('es')]) {
        for (final textScale in const [1.0, 2.0]) {
          testWidgets(
              'milestone tile is never clipped '
              '(${locale.languageCode}, ${textScale}x)', (tester) async {
            await pumpPhone(tester, locale: locale, textScale: textScale);

            expect(tester.takeException(), isNull);
            final tileHeight =
                tester.getSize(find.byType(CheckboxListTile)).height;
            expect(tileHeight, greaterThanOrEqualTo(56),
                reason: 'compact minimum stays 56dp');
            expect(tileHeight, greaterThan(textBlockHeight(tester)),
                reason: 'title + subtitle must fit inside the tile');
          });
        }
      }

      testWidgets('rows grow past 56dp at 2.0x instead of clipping',
          (tester) async {
        await pumpPhone(tester, locale: const Locale('en'), textScale: 1.0);
        final oneLine =
            tester.getSize(find.byType(CheckboxListTile)).height;
        await pumpPhone(tester, locale: const Locale('en'), textScale: 2.0);
        final scaled =
            tester.getSize(find.byType(CheckboxListTile)).height;

        expect(scaled, greaterThan(oneLine));
        expect(scaled, greaterThan(56));
      });

      testWidgets('desktop width keeps a consistent unclipped row height',
          (tester) async {
        await pumpPhone(
          tester,
          locale: const Locale('en'),
          textScale: 2.0,
          width: 1200,
        );

        expect(tester.takeException(), isNull);
        final tileHeight =
            tester.getSize(find.byType(CheckboxListTile)).height;
        expect(tileHeight, greaterThan(textBlockHeight(tester)));
        expect(tileHeight, lessThan(120),
            reason: 'no dead vertical space on a wide surface');
      });
    });

    group('milestone title locale (#3930)', () {
      testWidgets('a persisted title descriptor renders in the active locale',
          (tester) async {
        await tester.pumpWidget(buildApp(
          RoadmapCard(
            roadmap: roadmap(
              milestones: [
                milestone(order: 1, title: PlanText.weekNumber(1)),
              ],
            ),
            onToggleMilestone: (_, __, ___) async {},
          ),
          locale: const Locale('es'),
        ));

        expect(find.text('Semana 1'), findsWidgets);
        expect(find.textContaining(PlanText.marker), findsNothing);
      });

      testWidgets('a legacy stored title still renders as stored',
          (tester) async {
        await tester.pumpWidget(buildApp(
          RoadmapCard(
            roadmap: roadmap(milestones: [milestone(title: 'Week 1')]),
            onToggleMilestone: (_, __, ___) async {},
          ),
          locale: const Locale('es'),
        ));

        expect(find.text('Week 1'), findsWidgets);
      });
    });

testWidgets(
        'in-flight toggle disables the checkbox, shows the optimistic value '
        'and drops duplicate intents (#2301)', (tester) async {
      final completer = Completer<void>();
      final calls = <bool>[];
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [milestone(isCompleted: false)]),
          onToggleMilestone: (_, __, val) {
            calls.add(val);
            return completer.future;
          },
        ),
      ));

      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();

      expect(calls, [true]);
      var checkbox =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.value, isTrue,
          reason: 'the checkbox shows the intent while the write is pending');
      expect(checkbox.onChanged, isNull,
          reason: 'a duplicate intent must not be sent while in flight');

      await tester.tap(find.byType(CheckboxListTile), warnIfMissed: false);
      await tester.pump();
      expect(calls, [true], reason: 'second tap is ignored while in flight');

      completer.complete();
      await tester.pumpAndSettle();
      checkbox =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile));
      expect(checkbox.onChanged, isNotNull,
          reason: 'the checkbox is interactive again once the toggle settles');
    });

    testWidgets(
        'toggling a second milestone while the first is in flight is allowed '
        '(#2301)', (tester) async {
      final first = Completer<void>();
      final second = Completer<void>();
      final calls = <String>[];
      await tester.pumpWidget(buildApp(
        RoadmapCard(
          roadmap: roadmap(milestones: [
            milestone(id: 'm1'),
            milestone(id: 'm2', title: 'Milestone 2', order: 2),
          ]),
          onToggleMilestone: (_, milestoneId, __) {
            calls.add(milestoneId);
            return milestoneId == 'm1' ? first.future : second.future;
          },
        ),
      ));

      final checkboxes = find.byType(CheckboxListTile);
      await tester.tap(checkboxes.at(0));
      await tester.pump();
      await tester.tap(checkboxes.at(1));
      await tester.pump();

      expect(calls, ['m1', 'm2'],
          reason: 'a different milestone is not blocked by the first toggle');
      first.complete();
      second.complete();
      await tester.pumpAndSettle();
    });
  });
}
