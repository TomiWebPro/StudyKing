import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/presentation/widgets/subject_progress_tabs.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakePlannerService extends PlannerService {
  final PersonalLearningPlan? plan;
  _FakePlannerService(this.plan)
    : super(lessonAgentService: null, localeName: 'en');

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    return Result.success(plan);
  }

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getMissedLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, int>>> getAdherenceMetrics() async {
    return Result.success({});
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async {
    return Result.success([]);
  }
}

Widget buildApp(
  Widget widget, {
  PersonalLearningPlan? plan,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      plannerServiceProvider.overrideWithValue(_FakePlannerService(plan)),
      syllabusProgressForCardsProvider('student').overrideWith(
        (_) async => {
          'math': SyllabusProgressScope(masteryStates: [], totalTopics: 1),
          'physics': SyllabusProgressScope(masteryStates: [], totalTopics: 2),
        },
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: widget),
    ),
  );
}

void main() {
  group('SubjectProgressTabs', () {
    testWidgets('returns SizedBox.shrink when plan is null', (tester) async {
      await tester.pumpWidget(buildApp(const SubjectProgressTabs()));

      expect(find.byType(SizedBox), findsOneWidget);
    });

    testWidgets('a shared day counts only the subject\'s own topics (#4081)',
        (tester) async {
      Map<String, dynamic> topic(String id, String subject) => {
            'topicId': id,
            'topicTitle': id,
            'reason': 'New',
            'subjectId': subject,
          };
      final day = {
        'date': '2026-01-01',
        'dayNumber': 1,
        'priorityTopics': [
          topic('m1', 'math'),
          topic('p1', 'physics'),
          topic('p2', 'physics'),
          topic('untagged', ''),
        ],
        'targetQuestions': 1,
        'targetMinutes': 10,
      };
      final secondDay = {
        ...day,
        'date': '2026-01-02',
        'dayNumber': 2,
        'priorityTopics': [topic('m1', 'math')],
      };
      final plan = PersonalLearningPlan(
        studentId: 'student',
        generatedAt: DateTime(2026),
        dailyPlans: [],
        summary: PlanSummary(
          totalQuestions: 1,
          totalMinutes: 10,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 1,
          focusAreas: [],
        ),
        recommendations: [],
        metadata: {
          'syllabus_goals': [
            SyllabusGoal(
                    subjectId: 'math', subjectTitle: 'Math', targetDays: 2)
                .toJson(),
            SyllabusGoal(
                    subjectId: 'physics',
                    subjectTitle: 'Physics',
                    targetDays: 1)
                .toJson(),
          ],
          'subject_plans': {
            'math': [day, secondDay],
            'physics': [day],
          },
        },
      );
      await tester.pumpWidget(buildApp(
        const SingleChildScrollView(
          child: SubjectProgressTabs(fixedStudentId: 'student'),
        ),
        plan: plan,
      ));
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(SubjectProgressTabs)),
        listen: false,
      );
      await scope.read(plannerProvider.notifier).loadExistingPlan();
      await tester.pumpAndSettle();
      expect(find.text('2 days, 1 topic'), findsOneWidget);
      expect(find.text('1 day, 2 topics'), findsOneWidget);
    });

    for (final (language, days, expected) in [
      ('en', 1, '1 day, 1 topic'),
      ('es', 1, '1 día, 1 tema'),
      ('en', 12345, '12,345 days, 1 topic'),
      ('es', 12345, '12.345 días, 1 tema'),
    ]) {
      testWidgets('localizes $expected', (tester) async {
        final goal = SyllabusGoal(
          subjectId: 'math',
          subjectTitle: 'Math',
          targetDays: days,
        );
        final plan = PersonalLearningPlan(
          studentId: 'student',
          generatedAt: DateTime(2026),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 1,
            totalMinutes: 10,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 1,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [goal.toJson()],
            'subject_plans': {
              'math': [
                {
                  'date': '2026-01-01',
                  'dayNumber': 1,
                  'priorityTopics': [
                    {
                      'topicId': 'one',
                      'topicTitle': 'Algebra',
                      'reason': 'New',
                    },
                  ],
                  'targetQuestions': 1,
                  'targetMinutes': 10,
                },
              ],
            },
          },
        );
        await tester.pumpWidget(
          buildApp(
            const SubjectProgressTabs(fixedStudentId: 'student'),
            plan: plan,
            locale: Locale(language),
          ),
        );
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(SubjectProgressTabs)),
          listen: false,
        );
        await scope.read(plannerProvider.notifier).loadExistingPlan();
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        final l10n = AppLocalizations.of(
          tester.element(find.byType(SubjectProgressTabs)),
        )!;
        expect(
          l10n.daysAndTopics(3, 3),
          language == 'es' ? '3 días, 3 temas' : '3 days, 3 topics',
        );
      });
    }

    testWidgets('renders without error', (tester) async {
      await tester.pumpWidget(buildApp(const SubjectProgressTabs()));

      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'renders one card per subject and the subject name exactly once',
      (tester) async {
        final plan = PersonalLearningPlan(
          studentId: 'student',
          generatedAt: DateTime(2026),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 1,
            totalMinutes: 10,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 1,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(
                subjectId: 'math',
                subjectTitle: 'Math',
                targetDays: 30,
              ).toJson(),
            ],
          },
        );
        await tester.pumpWidget(
          buildApp(
            const SubjectProgressTabs(fixedStudentId: 'student'),
            plan: plan,
          ),
        );
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(SubjectProgressTabs)),
          listen: false,
        );
        await scope.read(plannerProvider.notifier).loadExistingPlan();
        await tester.pumpAndSettle();

        // The embedded syllabus progress must not repeat the subject title
        // in its own header row.
        expect(find.text('Math Syllabus'), findsNothing);
        expect(find.text('Math'), findsOneWidget);
        // One card border per subject: the progress bar lives inside exactly
        // one Card (the outer subject card), not a nested duplicate.
        expect(
          find.ancestor(
            of: find.byType(LinearProgressIndicator),
            matching: find.byType(Card),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'surfaces an error with retry when the shared progress read fails',
      (tester) async {
        var calls = 0;
        final plan = PersonalLearningPlan(
          studentId: 'student',
          generatedAt: DateTime(2026),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 1,
            totalMinutes: 10,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 1,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(
                subjectId: 'math',
                subjectTitle: 'Math',
                targetDays: 1,
              ).toJson(),
            ],
          },
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              plannerServiceProvider.overrideWithValue(
                _FakePlannerService(plan),
              ),
              syllabusProgressForCardsProvider('student').overrideWith((
                _,
              ) async {
                calls++;
                throw StateError('mastery read failed');
              }),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: const Scaffold(
                body: SubjectProgressTabs(fixedStudentId: 'student'),
              ),
            ),
          ),
        );
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(SubjectProgressTabs)),
          listen: false,
        );
        await scope.read(plannerProvider.notifier).loadExistingPlan();
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SubjectProgressTabs)),
        )!;
        expect(find.text(l10n.somethingWentWrong), findsOneWidget);
        expect(find.text(l10n.retry), findsOneWidget);
        // No fabricated 0% progress card while the shared read is failing.
        expect(find.byType(LinearProgressIndicator), findsNothing);

        final before = calls;
        await tester.tap(find.text(l10n.retry));
        await tester.pumpAndSettle();
        expect(calls, greaterThan(before));
      },
    );

    testWidgets(
      'subject goal card inset and stack gap follow the responsive token',
      (tester) async {
        tester.view.physicalSize = const Size(375, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final plan = PersonalLearningPlan(
          studentId: 'student',
          generatedAt: DateTime(2026),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 1,
            totalMinutes: 10,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 1,
            focusAreas: [],
          ),
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              SyllabusGoal(
                subjectId: 'math',
                subjectTitle: 'Math',
                targetDays: 30,
              ).toJson(),
            ],
          },
        );
        await tester.pumpWidget(
          buildApp(
            const SubjectProgressTabs(fixedStudentId: 'student'),
            plan: plan,
          ),
        );
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(SubjectProgressTabs)),
          listen: false,
        );
        await scope.read(plannerProvider.notifier).loadExistingPlan();
        await tester.pumpAndSettle();

        var card = tester.widget<Card>(
          find
              .ancestor(of: find.text('Math'), matching: find.byType(Card))
              .first,
        );
        expect((card.child! as Padding).padding, const EdgeInsets.all(12));
        expect(card.margin, const EdgeInsets.only(bottom: 8));

        for (final (width, inset, gap) in [
          (700.0, 16.0, 12.0),
          (1000.0, 20.0, 16.0),
          (1200.0, 20.0, 20.0),
        ]) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpAndSettle();

          card = tester.widget<Card>(
            find
                .ancestor(of: find.text('Math'), matching: find.byType(Card))
                .first,
          );
          expect(
            (card.child! as Padding).padding,
            EdgeInsets.all(inset),
            reason: 'card inset at ${width}px',
          );
          expect(
            card.margin,
            EdgeInsets.only(bottom: gap),
            reason: 'stack gap at ${width}px',
          );
        }
      },
    );
  });
}
