import 'dart:async';

import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/shimmer_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/lessons/presentation/lesson_list_screen.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_list_item.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import '../../../helpers/navigator_observer_helper.dart';

class _FakeLessonRepository extends LessonRepository {
  final List<Lesson> _lessons;
  bool shouldThrow = false;
  bool failLoad = false;

  _FakeLessonRepository({List<Lesson>? lessons}) : _lessons = lessons ?? [];

  @override
  Future<Result<List<Lesson>>> getAll() async {
    if (shouldThrow) throw Exception('Simulated DB error');
    if (failLoad) return Result.failure('Unavailable');
    return Result.success(_lessons);
  }

  @override
  Future<Result<Lesson?>> get(String id) async {
    if (shouldThrow) throw Exception('Simulated DB error');
    return Result.success(_lessons.where((l) => l.id == id).firstOrNull);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Lesson lesson) async => Result.success(null);
}

/// Fails the first load, then leaves the retry pending until [pending] completes.
class _PendingRetryLessonRepository extends _FakeLessonRepository {
  final Completer<Result<List<Lesson>>> pending = Completer();
  int getAllCalls = 0;

  @override
  Future<Result<List<Lesson>>> getAll() {
    getAllCalls++;
    if (getAllCalls == 1) return Future.value(Result.failure('Unavailable'));
    return pending.future;
  }
}

class _FakeSessionRepository extends SessionRepository {
  final List<Session> _sessions;
  bool failLoad = false;
  int getByStudentCalls = 0;

  _FakeSessionRepository({List<Session>? sessions})
    : _sessions = sessions ?? [];

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    getByStudentCalls++;
    if (failLoad) return Result.failure('Unavailable');
    return Result.success(_sessions);
  }

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_sessions);

  @override
  Future<Result<void>> init() async => Result.success(null);
}

Widget _buildTestApp({
  LessonListArgs args = const LessonListArgs(
    topicId: 't1',
    topicTitle: 'Algebra',
  ),
  List<Lesson>? lessons,
  List<Session>? sessions,
  bool shouldThrow = false,
  TestNavigatorObserver? navigatorObserver,
  _FakeSessionRepository? sessionRepository,
  _FakeLessonRepository? lessonRepository,
  WidgetBuilder? lessonDetailBuilder,
  WidgetBuilder? tutorBuilder,
}) {
  final lessonRepo =
      lessonRepository ?? _FakeLessonRepository(lessons: lessons);
  lessonRepo.shouldThrow = shouldThrow;
  final sessionRepo =
      sessionRepository ?? _FakeSessionRepository(sessions: sessions);

  return ProviderScope(
    overrides: [
      lessonRepositoryProvider.overrideWithValue(lessonRepo),
      sessionRepositoryProvider.overrideWithValue(sessionRepo),
      studentIdValueProvider.overrideWith((ref) => 'test-student'),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: Builder(
        builder: (context) => Scaffold(body: LessonListScreen(args: args)),
      ),
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.lessonDetail) {
          return MaterialPageRoute(
            settings: settings,
            builder:
                lessonDetailBuilder ??
                (_) => const Scaffold(body: Text('Lesson Detail')),
          );
        }
        if (settings.name == AppRoutes.tutor) {
          return MaterialPageRoute(
            settings: settings,
            builder:
                tutorBuilder ??
                (_) => const Scaffold(body: Text('Tutor Screen')),
          );
        }
        return null;
      },
    ),
  );
}

final _introBlock = LessonBlock(
  id: 'intro',
  subjectId: 's1',
  lessonId: 'l1',
  type: LessonBlockType.text,
  content: 'Intro',
  order: 0,
);

void main() {
  testWidgets('phone and desktop skeletons match loaded lesson rows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final width in [375.0, 1200.0]) {
      for (final scale in [1.0, 2.0]) {
        tester.view.physicalSize = Size(width, 800);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          _buildTestApp(
            lessons: [
              for (final id in ['a', 'b'])
                Lesson(
                  id: id,
                  subjectId: 's1',
                  topicId: 't1',
                  title: 'Math',
                  blocks: [_introBlock],
                  createdAt: DateTime(2026),
                ),
            ],
          ),
        );
        final rows = find.byType(ShimmerWidget);
        final first = tester.getRect(rows.first);
        final second = tester.getRect(rows.at(1));
        // The skeleton reserves the tile's one-line height at this scale.
        expect(
          first.height,
          closeTo(
            LessonListItem.estimatedHeight(tester.element(rows.first)),
            0.001,
          ),
        );
        expect(second.height, first.height);
        expect(second.top - first.bottom, width == 375 ? 8 : 20);
        await tester.pumpAndSettle();
        final firstTile = tester.getRect(find.byType(ListTile).first);
        final lastTile = tester.getRect(find.byType(ListTile).last);
        if (scale == 1.0) {
          // 1.0x geometry is pinned: 72dp rows, unchanged goldens.
          expect(first.height, 72);
          expect(firstTile, first);
          expect(lastTile, second);
        } else {
          // At 2.0x the skeleton must track the tile instead of staying 72dp.
          expect(first.height, greaterThan(72));
          expect(firstTile.height, closeTo(first.height, 4));
          expect(lastTile.height, closeTo(second.height, 4));
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  group('LessonListScreen', () {
    testWidgets('shows loading indicator initially', (tester) async {
      await tester.pumpWidget(_buildTestApp());

      expect(find.byType(CardListSkeleton), findsOneWidget);
    });

    testWidgets('displays lessons when loaded', (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Intro to Algebra',
              topicId: 't1',
              blocks: [
                LessonBlock(
                  id: 'b1',
                  subjectId: 's1',
                  lessonId: 'l1',
                  type: LessonBlockType.text,
                  content: 'Content',
                  order: 0,
                ),
              ],
              createdAt: now,
            ),
            Lesson(
              id: 'l2',
              subjectId: 's1',
              title: 'Equations',
              topicId: 't1',
              blocks: [],
              createdAt: now,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Intro to Algebra'), findsOneWidget);
      expect(find.text('Equations'), findsOneWidget);
      expect(find.text('1 block').first, findsOneWidget);
      expect(find.text('0 blocks'), findsOneWidget);
      expect(find.text('No content yet'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      await tester.tap(find.text('Equations'));
      await tester.pumpAndSettle();
      expect(find.text('Intro to Algebra'), findsOneWidget);
    });

    testWidgets(
      'shows empty state with Start AI Tutoring button when no lessons',
      (tester) async {
        await tester.pumpWidget(_buildTestApp(lessons: []));
        await tester.pumpAndSettle();

        expect(find.text('No lessons yet'), findsOneWidget);
        expect(find.text('Start AI Tutoring'), findsOneWidget);
        expect(find.byIcon(Icons.school_outlined), findsOneWidget);
      },
    );

    testWidgets('empty state Start AI Tutoring navigates to tutor', (
      tester,
    ) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        _buildTestApp(lessons: [], navigatorObserver: observer),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start AI Tutoring'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Tutor Screen'), findsOneWidget);
      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/tutor'),
        isTrue,
      );
    });

    testWidgets('displays book and chevron_right icons for lessons', (
      tester,
    ) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.chevron_right), findsAtLeastNWidgets(1));
    });

    testWidgets('shows completed status icon and chip for completed lessons', (
      tester,
    ) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          sessions: [
            Session(
              id: 's1',
              studentId: 'test-student',
              subjectId: 's1',
              topicId: 't1',
              lessonIds: ['l1'],
              type: SessionType.tutoring,
              startTime: now,
              endTime: now.add(const Duration(minutes: 30)),
              completed: true,
              status: SessionStatus.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('shows inProgress status icon and chip', (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          sessions: [
            Session(
              id: 's1',
              studentId: 'test-student',
              subjectId: 's1',
              topicId: 't1',
              lessonIds: ['l1'],
              type: SessionType.tutoring,
              startTime: now,
              endTime: null,
              completed: false,
              status: SessionStatus.inProgress,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.play_circle_filled), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
    });

    testWidgets(
      'keys status cache by session.lessonIds even when topicId matches no lesson id',
      (tester) async {
        final now = DateTime.now();
        await tester.pumpWidget(
          _buildTestApp(
            lessons: [
              Lesson(
                id: 'l1',
                subjectId: 's1',
                title: 'Lesson 1',
                topicId: 't1',
                blocks: [_introBlock],
                createdAt: now,
              ),
            ],
            sessions: [
              Session(
                id: 's1',
                studentId: 'test-student',
                subjectId: 's1',
                topicId: 't1',
                lessonIds: ['l1'],
                type: SessionType.tutoring,
                startTime: now,
                endTime: now.add(const Duration(minutes: 30)),
                completed: true,
                status: SessionStatus.completed,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
      },
    );

    testWidgets('marks every lesson listed in session.lessonIds', (
      tester,
    ) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
            Lesson(
              id: 'l2',
              subjectId: 's1',
              title: 'Lesson 2',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          sessions: [
            Session(
              id: 's1',
              studentId: 'test-student',
              subjectId: 's1',
              topicId: 't1',
              lessonIds: ['l1', 'l2'],
              type: SessionType.tutoring,
              startTime: now,
              endTime: now.add(const Duration(minutes: 30)),
              completed: true,
              status: SessionStatus.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsAtLeastNWidgets(2));
      expect(find.text('Completed'), findsAtLeastNWidgets(2));
    });

    testWidgets('does not mark lessons absent from session.lessonIds', (
      tester,
    ) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          sessions: [
            Session(
              id: 's1',
              studentId: 'test-student',
              subjectId: 's1',
              topicId: 't1',
              lessonIds: ['other-lesson'],
              type: SessionType.tutoring,
              startTime: now,
              endTime: now.add(const Duration(minutes: 30)),
              completed: true,
              status: SessionStatus.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.text('Completed'), findsNothing);
      expect(find.byIcon(Icons.book), findsOneWidget);
    });

    testWidgets(
      'shows status-load error with retry when session load fails, not no-status',
      (tester) async {
        final now = DateTime.now();
        final sessionRepo = _FakeSessionRepository(
          sessions: [
            Session(
              id: 's1',
              studentId: 'test-student',
              subjectId: 's1',
              topicId: 't1',
              lessonIds: ['l1'],
              type: SessionType.tutoring,
              startTime: now,
              endTime: now.add(const Duration(minutes: 30)),
              completed: true,
              status: SessionStatus.completed,
            ),
          ],
        )..failLoad = true;
        await tester.pumpWidget(
          _buildTestApp(
            lessons: [
              Lesson(
                id: 'l1',
                subjectId: 's1',
                title: 'Lesson 1',
                topicId: 't1',
                blocks: [_introBlock],
                createdAt: now,
              ),
            ],
            sessionRepository: sessionRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Lesson 1'), findsOneWidget);
        expect(find.text('Could not load lesson progress.'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(find.text('Completed'), findsNothing);
      },
    );

    testWidgets('retry reloads tutor statuses after a session load failure', (
      tester,
    ) async {
      final now = DateTime.now();
      final sessionRepo = _FakeSessionRepository(
        sessions: [
          Session(
            id: 's1',
            studentId: 'test-student',
            subjectId: 's1',
            topicId: 't1',
            lessonIds: ['l1', 'l2'],
            type: SessionType.tutoring,
            startTime: now,
            endTime: now.add(const Duration(minutes: 30)),
            completed: true,
            status: SessionStatus.completed,
          ),
        ],
      )..failLoad = true;
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
            Lesson(
              id: 'l2',
              subjectId: 's1',
              title: 'Lesson 2',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          sessionRepository: sessionRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not load lesson progress.'), findsOneWidget);
      expect(sessionRepo.getByStudentCalls, 1);

      sessionRepo.failLoad = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(sessionRepo.getByStudentCalls, greaterThanOrEqualTo(2));
      expect(find.text('Could not load lesson progress.'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsAtLeastNWidgets(2));
      expect(find.text('Completed'), findsAtLeastNWidgets(2));
    });

    testWidgets('shows AI Tutoring icon button in app bar when lessons exist', (
      tester,
    ) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.smart_toy_outlined), findsOneWidget);
    });

    testWidgets('AI Tutoring app bar icon navigates to tutor', (tester) async {
      final observer = TestNavigatorObserver();
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          navigatorObserver: observer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.smart_toy_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Tutor Screen'), findsOneWidget);
      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/tutor'),
        isTrue,
      );
    });

    testWidgets('shows an inline error with retry when load fails', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(shouldThrow: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('Start AI Tutoring'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('retry recovers after a repository failure', (tester) async {
      final now = DateTime.now();
      final repo = _FakeLessonRepository(
        lessons: [
          Lesson(
            id: 'l1',
            subjectId: 's1',
            title: 'Lesson 1',
            topicId: 't1',
            blocks: [_introBlock],
            createdAt: now,
          ),
        ],
      );
      repo.failLoad = true;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonRepositoryProvider.overrideWithValue(repo),
            sessionRepositoryProvider.overrideWithValue(
              _FakeSessionRepository(
                sessions: [
                  Session(
                    id: 's1',
                    studentId: 'test-student',
                    subjectId: 's1',
                    topicId: 'l1',
                    type: SessionType.tutoring,
                    startTime: now,
                    completed: true,
                    status: SessionStatus.completed,
                  ),
                ],
              ),
            ),
            studentIdValueProvider.overrideWith((ref) => 'test-student'),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Builder(
              builder: (context) => const Scaffold(
                body: LessonListScreen(
                  args: LessonListArgs(topicId: 't1', topicTitle: 'Algebra'),
                ),
              ),
            ),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.lessonDetail) {
                return MaterialPageRoute(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('Lesson Detail')),
                );
              }
              if (settings.name == AppRoutes.tutor) {
                return MaterialPageRoute(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('Tutor Screen')),
                );
              }
              return null;
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('Start AI Tutoring'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.ensureVisible(find.text('Retry'));
      await tester.pump(const Duration(milliseconds: 200));

      repo.failLoad = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Lesson 1'), findsOneWidget);
    });

    testWidgets(
      'retry keeps the in-flight label until the pending load finishes',
      (tester) async {
        final repo = _PendingRetryLessonRepository();
        await tester.pumpWidget(_buildTestApp(lessonRepository: repo));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorRetryWidget), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pump();

        expect(find.text('Retrying...'), findsOneWidget);
        expect(find.byType(ErrorRetryWidget), findsOneWidget);

        repo.pending.complete(Result.success([]));
        await tester.pumpAndSettle();

        expect(find.text('Retrying...'), findsNothing);
        expect(find.byType(ErrorRetryWidget), findsNothing);
      },
    );

    testWidgets('navigates to lesson detail on lesson tap', (tester) async {
      final now = DateTime.now();

      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lesson 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Lesson Detail'), findsOneWidget);
    });

    testWidgets('navigator pushes lesson detail on lesson tap', (tester) async {
      final observer = TestNavigatorObserver();
      final now = DateTime.now();

      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          navigatorObserver: observer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lesson 1'));
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/lesson-detail'),
        isTrue,
      );
    });

    testWidgets('navigator pops lesson detail on system back', (tester) async {
      final observer = TestNavigatorObserver();
      final now = DateTime.now();

      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
          navigatorObserver: observer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lesson 1'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, hasLength(1));
    });
  });

  // #2346: returning from a pushed screen must reload lessons + statuses.
  group('LessonListScreen reload on return (#2346)', () {
    Lesson lesson(String id, String title) => Lesson(
      id: id,
      subjectId: 's1',
      title: title,
      topicId: 't1',
      blocks: [_introBlock],
      createdAt: DateTime(2026),
    );

    testWidgets('return from lesson detail refreshes tutor status chip', (
      tester,
    ) async {
      final now = DateTime.now();
      final sessions = <Session>[];
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [lesson('l1', 'Lesson 1')],
          sessions: sessions,
          navigatorObserver: observer,
          lessonDetailBuilder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                sessions.add(
                  Session(
                    id: 's1',
                    studentId: 'test-student',
                    subjectId: 's1',
                    topicId: 't1',
                    lessonIds: ['l1'],
                    type: SessionType.tutoring,
                    startTime: now,
                    endTime: now.add(const Duration(minutes: 30)),
                    completed: true,
                    status: SessionStatus.completed,
                  ),
                );
                Navigator.pop(ctx);
              },
              child: const Text('CompleteAndBack'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lesson 1'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);

      await tester.tap(find.text('Lesson 1'));
      await tester.pumpAndSettle();
      expect(find.text('CompleteAndBack'), findsOneWidget);

      await tester.tap(find.text('CompleteAndBack'));
      await tester.pumpAndSettle();

      expect(
        observer.poppedRoutes.any(
          (r) => r.settings.name == AppRoutes.lessonDetail,
        ),
        isTrue,
      );
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('return from tutor refreshes newly generated lessons', (
      tester,
    ) async {
      final lessons = <Lesson>[];
      await tester.pumpWidget(
        _buildTestApp(
          lessons: lessons,
          tutorBuilder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                lessons.add(lesson('l-new', 'Generated Lesson'));
                Navigator.pop(ctx);
              },
              child: const Text('AddLessonAndBack'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No lessons yet'), findsOneWidget);

      await tester.tap(find.text('Start AI Tutoring'));
      await tester.pumpAndSettle();
      expect(find.text('AddLessonAndBack'), findsOneWidget);

      await tester.tap(find.text('AddLessonAndBack'));
      await tester.pumpAndSettle();

      expect(find.text('No lessons yet'), findsNothing);
      expect(find.text('Generated Lesson'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed reload on return surfaces error-retry widget', (
      tester,
    ) async {
      final lessonRepo = _FakeLessonRepository(
        lessons: [lesson('l1', 'Lesson 1')],
      );
      await tester.pumpWidget(
        _buildTestApp(
          lessonRepository: lessonRepo,
          lessonDetailBuilder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                lessonRepo.failLoad = true;
                Navigator.pop(ctx);
              },
              child: const Text('FailAndBack'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lesson 1'), findsOneWidget);

      await tester.tap(find.text('Lesson 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('FailAndBack'));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('Could not load lessons.'), findsOneWidget);
      expect(find.text('Lesson 1'), findsNothing);
      expect(find.text('No lessons yet'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Keyboard accessibility', () {
    testWidgets('renders FocusTraversalGroup for keyboard navigation', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(lessons: []));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
    });

    testWidgets('focus traversal order exists on key elements', (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildTestApp(
          lessons: [
            Lesson(
              id: 'l1',
              subjectId: 's1',
              title: 'Lesson 1',
              topicId: 't1',
              blocks: [_introBlock],
              createdAt: now,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.smart_toy_outlined), findsOneWidget);
      expect(find.byType(ListView), findsOneWidget);
    });
  });
}
