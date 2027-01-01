// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/practice/presentation/widgets/weak_areas_sheet.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class FakeMasteryGraphService extends MasteryGraphService {
  static final Logger _logger = const Logger('FakeMasteryGraphService');
  bool fail = false;
  final List<MasteryState> weakTopics;
  final List<MasteryState> all;

  FakeMasteryGraphService({
    this.weakTopics = const [],
    this.all = const [],
  });

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(
    String studentId,
  ) async => Result.success(all);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    _logger.w('FakeMasteryGraphService.getWeakTopics called for $studentId');
    if (fail) return Result.failure('offline');
    return Result.success(weakTopics);
  }
}

class FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student');
}

Widget _buildTestApp(Widget child, FakeMasteryGraphService masteryService) {
  return ProviderScope(
    overrides: [
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      masteryGraphServiceProvider.overrideWithValue(masteryService),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

Subject _subject({required String id, required List<String> topicIds}) =>
    Subject(id: id, name: id, topicIds: topicIds, createdAt: DateTime(2020));

MasteryState _weakTopic(String topicId) => MasteryState(
  studentId: 'test-student',
  topicId: topicId,
  lastAttempt: DateTime(2020),
  lastUpdated: DateTime(2020),
);

void main() {
  group('WeakAreasSheet', () {
    testWidgets('a failed query offers retry before showing success', (
      tester,
    ) async {
      final service = FakeMasteryGraphService(all: [_weakTopic('strong')])
        ..fail = true;
      await tester.pumpWidget(
        _buildTestApp(
          WeakAreasSheet(subjects: const [], onSubjectSelected: (_) {}),
          service,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.text('Could not load weak areas.'), findsOneWidget);
      service.fail = false;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('lists the subject a mastery record belongs to (#3802)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          WeakAreasSheet(
            subjects: [_subject(id: 'Mathematics', topicIds: const [])],
            onSubjectSelected: (_) {},
          ),
          FakeMasteryGraphService(weakTopics: [
            _weakTopic('switched-syllabus').copyWith(subjectId: 'Mathematics'),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('1 weak topic'), findsOneWidget);
    });

    testWidgets('shows only subjects with weak topics and a count', (
      tester,
    ) async {
      final weakSubject = _subject(id: 'Mathematics', topicIds: ['t1', 't2']);
      final strongSubject = _subject(id: 'Physics', topicIds: ['t3']);

      await tester.pumpWidget(
        _buildTestApp(
          WeakAreasSheet(
            subjects: [weakSubject, strongSubject],
            onSubjectSelected: (_) {},
          ),
          FakeMasteryGraphService(weakTopics: [_weakTopic('t1')]),
        ),
      );
      // Allow the async weak-topics fetch to resolve.
      await tester.pumpAndSettle();

      // Only the weak subject is shown: Physics (no weak topics) is filtered out.
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Physics'), findsNothing);

      // The weak-topic count annotation is present.
      expect(find.text('1 weak topic'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Mathematics, 1 weak topic'),
        findsOneWidget,
      );
      expect(find.text('Weak Areas'), findsOneWidget);
    });

    testWidgets('calls onSubjectSelected with the weak subject', (
      tester,
    ) async {
      Subject? selected;
      final weakSubject = _subject(id: 'Mathematics', topicIds: ['t1', 't2']);

      await tester.pumpWidget(
        _buildTestApp(
          WeakAreasSheet(
            subjects: [weakSubject],
            onSubjectSelected: (s) => selected = s,
          ),
          FakeMasteryGraphService(weakTopics: [_weakTopic('t1')]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mathematics'));
      await tester.pumpAndSettle();

      expect(selected, isNotNull);
      expect(selected!.id, 'Mathematics');
    });

    testWidgets(
      'shows noWeakAreasFound empty state when no weak topics exist',
      (tester) async {
        final subjects = [
          _subject(id: 'Mathematics', topicIds: ['t1']),
          _subject(id: 'Physics', topicIds: ['t2']),
        ];

        await tester.pumpWidget(
          _buildTestApp(
            WeakAreasSheet(subjects: subjects, onSubjectSelected: (_) {}),
            FakeMasteryGraphService(all: [_weakTopic('strong')]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mathematics'), findsNothing);
        expect(find.text('Physics'), findsNothing);
        expect(
          find.text('No weak areas found. Keep up the great work!'),
          findsOneWidget,
        );
      },
    );

    testWidgets('does not praise a student who has not answered anything', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          WeakAreasSheet(subjects: const [], onSubjectSelected: (_) {}),
          FakeMasteryGraphService(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('No weak areas found. Keep up the great work!'),
        findsNothing,
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(WeakAreasSheet)),
      )!;
      expect(find.text(l10n.noAnswersForWeakAreas), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testWidgets('static show displays the weak-areas filtered sheet', (
      tester,
    ) async {
      final weakSubject = _subject(id: 'Mathematics', topicIds: ['t1']);
      final strongSubject = _subject(id: 'Physics', topicIds: ['t2']);
      Subject? selected;

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                WeakAreasSheet.show(
                  context,
                  subjects: [weakSubject, strongSubject],
                  onSubjectSelected: (s) => selected = s,
                );
              },
              child: const Text('Show Sheet'),
            ),
          ),
          FakeMasteryGraphService(weakTopics: [_weakTopic('t1')]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Physics'), findsNothing);

      await tester.tap(find.text('Mathematics'));
      await tester.pumpAndSettle();

      expect(selected, isNotNull);
      expect(selected!.id, 'Mathematics');
    });

    testWidgets('both states can be closed without practising (#4343)', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 800);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final weak in [
        <MasteryState>[],
        [_weakTopic('t1')],
      ]) {
        Subject? selected;
        await tester.pumpWidget(
          _buildTestApp(
            Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => WeakAreasSheet.show(
                  context,
                  subjects: [
                    _subject(id: 'Mathematics', topicIds: ['t1']),
                  ],
                  onSubjectSelected: (s) => selected = s,
                ),
                child: const Text('Show Sheet'),
              ),
            ),
            FakeMasteryGraphService(weakTopics: weak),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Show Sheet'));
        await tester.pumpAndSettle();
        expect(find.byType(WeakAreasSheet), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(WeakAreasSheet), findsNothing);
        expect(selected, isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
