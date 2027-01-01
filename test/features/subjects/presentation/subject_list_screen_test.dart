import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart'
    show SubjectDigest, subjectDigestProvider;
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/presentation/subject_list_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeSubjectBox {
  final Map<String, Subject> _storage = {};
  void addSubject(Subject s) => _storage[s.id] = s;
  Subject? get(String id) => _storage[id];
  Iterable<Subject> get values => _storage.values.toList();
  Future<void> put(String id, Subject value) async => _storage[id] = value;
}

class _FakeSubjectRepository extends SubjectRepository {
  final _FakeSubjectBox _box;
  int getAllCalls = 0;
  _FakeSubjectRepository(this._box);

  @override
  Future<Result<List<Subject>>> getAll() async {
    getAllCalls++;
    return Result.success(_box.values.toList());
  }

  @override
  Future<Result<Subject?>> get(String id) async => Result.success(_box.get(id));

  @override
  Future<Result<void>> create(Subject subject) async {
    await _box.put(subject.id, subject);
    return Result.success(null);
  }
}

class _FakeSessionRepository extends SessionRepository {
  final Map<String, int> countsBySubject;
  final bool failOnRead;
  int getBySubjectCalls = 0;

  _FakeSessionRepository({this.countsBySubject = const {}, this.failOnRead = false});

  @override
  Future<Result<List<Session>>> getBySubject(String subjectId) async {
    getBySubjectCalls++;
    if (failOnRead) return Result.failure('box read failed');
    final count = countsBySubject[subjectId] ?? 0;
    return Result.success([
      for (var i = 0; i < count; i++)
        Session(
          id: 'sess-$subjectId-$i',
          studentId: 'student-1',
          subjectId: subjectId,
          startTime: DateTime(2026, 5, 18),
        ),
    ]);
  }
}

class _LoadingNotifier extends SubjectsRepositoryNotifier {
  @override
  Future<SubjectRepository> build() => Completer<SubjectRepository>().future;
}

class _ErrorSubjectRepository extends SubjectRepository {
  _ErrorSubjectRepository();

  @override
  Future<Result<List<Subject>>> getAll() async {
    throw Exception('Failed to load subjects');
  }
}

class _ResultFailureSubjectRepository extends SubjectRepository {
  @override
  Future<Result<List<Subject>>> getAll() async {
    return Result.failure('box read failed');
  }
}

class _FailingNotifier extends SubjectsRepositoryNotifier {
  @override
  Future<SubjectRepository> build() async {
    throw Exception('Repository failed to initialize');
  }
}

class _TestNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _TestNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

Route<dynamic>? _testRoute(RouteSettings settings) {
  if (settings.name == AppRoutes.subjectSelection) {
    return MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Selection Mock')),
      settings: settings,
    );
  }
  if (settings.name == AppRoutes.subjectDetail) {
    return MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Detail Mock')),
      settings: settings,
    );
  }
  if (settings.name == AppRoutes.topicList) {
    return MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Topic List Mock')),
      settings: settings,
    );
  }
  return null;
}

Widget _buildTestApp(
  SubjectRepository repo, {
  TestNavigatorObserver? navigatorObserver,
  SessionRepository? sessionRepo,
  ThemeData? theme,
  ThemeData? darkTheme,
  Map<String, SubjectDigest>? digest,
}) {
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
      sessionRepositoryProvider.overrideWithValue(
        sessionRepo ?? _FakeSessionRepository(),
      ),
      if (digest != null) subjectDigestProvider.overrideWith((_) => digest),
    ],
    child: MaterialApp(
      theme: theme,
      darkTheme: darkTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      onGenerateRoute: _testRoute,
      home: const SubjectListScreen(),
    ),
  );
}

Subject _subject({required String id, required String name, String? code, String color = '#2196F3'}) {
  return Subject(id: id, name: name, code: code, color: color);
}

void main() {
  group('in 2077', () {
    final theme = AppTheme.city2077Theme(brightness: Brightness.dark);
    final digest = <String, SubjectDigest>{
      's1': (due: 12, last: DateTime(2026, 12, 21)),
      's2': (due: 0, last: null),
    };

    Future<void> open(WidgetTester tester, Size size) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      addTearDown(tester.view.reset);
      final box = _FakeSubjectBox()
        ..addSubject(_subject(id: 's1', name: 'Physics', code: 'PHY'))
        ..addSubject(_subject(id: 's2', name: 'Biology'));
      await tester.pumpWidget(
        _buildTestApp(
          _FakeSubjectRepository(box),
          theme: theme,
          digest: digest,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('a subject is a plate that tells what is due', (tester) async {
      await open(tester, const Size(1200, 900));
      final first = tester.getRect(find.text('Physics'));
      final second = tester.getRect(find.text('Biology'));
      expect(first.top, second.top, reason: 'beside each other');
      expect(find.text('12'), findsOneWidget);
      await tester.tap(find.text('Physics'));
      await tester.pumpAndSettle();
      expect(find.text('Detail Mock'), findsOneWidget);
    });

    testWidgets('on a phone it is a row, with a mark if something is due', (
      tester,
    ) async {
      await open(tester, const Size(375, 812));
      expect(
        tester.getRect(find.text('Biology')).top,
        greaterThan(tester.getRect(find.text('Physics')).bottom),
      );
      expect(find.byType(N77Count), findsOneWidget);
      expect(find.text('12 due'), findsOneWidget);
    });
  });

  group('SubjectListScreen', () {
    testWidgets('shows empty state when no subjects', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('My Subjects'), findsOneWidget);
      expect(find.text('No subjects yet'), findsOneWidget);
      expect(find.text('Add your first subject to begin studying'), findsOneWidget);
    });

    testWidgets('add icon appears in appbar', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('1999: the entries follow a change of light', (tester) async {
      final box = _FakeSubjectBox()
        ..addSubject(_subject(id: '1', name: 'Mathematics', code: 'MATH101'));
      final repo = _FakeSubjectRepository(box);

      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      ThemeData theme(Brightness brightness) =>
          AppTheme.archive1999Theme(brightness: brightness);
      await tester.pumpWidget(_buildTestApp(
        repo,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
      ));
      for (final brightness in [
        Brightness.dark,
        Brightness.light,
        Brightness.dark,
      ]) {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.text('Mathematics')).style?.color,
          theme(brightness).extension<R99Style>()!.text,
          reason: '$brightness',
        );
      }
    });

    testWidgets('displays list of subjects', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Mathematics', code: 'MATH101'));
      box.addSubject(_subject(id: '2', name: 'Physics', code: 'PHY101'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('Physics'), findsOneWidget);
      expect(find.text('MATH101'), findsOneWidget);
      expect(find.text('PHY101'), findsOneWidget);
    });

    testWidgets('a rebuild does not re-read the subjects box (#2250)',
        (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Mathematics'));
      final repo = _FakeSubjectRepository(box);
      late StateSetter rebuildHost;

      await tester.pumpWidget(ProviderScope(
        overrides: [
          subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
          sessionRepositoryProvider.overrideWithValue(_FakeSessionRepository()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          onGenerateRoute: _testRoute,
          home: StatefulBuilder(
            builder: (context, setState) {
              rebuildHost = setState;
              // Non-const on purpose: an identical const widget would let
              // Flutter skip the child rebuild entirely.
              // ignore: prefer_const_constructors
              return SubjectListScreen();
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final callsAfterFirstBuild = repo.getAllCalls;
      expect(callsAfterFirstBuild, greaterThan(0));

      rebuildHost(() {});
      await tester.pumpAndSettle();

      expect(repo.getAllCalls, callsAfterFirstBuild);
      expect(find.text('Mathematics'), findsOneWidget);
    });

    testWidgets('shows a subject that was added on another tab', (tester) async {
      final box = _FakeSubjectBox();
      await tester.pumpWidget(_buildTestApp(_FakeSubjectRepository(box)));
      await tester.pumpAndSettle();
      expect(find.text('Physics'), findsNothing);

      box.addSubject(_subject(id: '1', name: 'Physics'));
      ProviderScope.containerOf(tester.element(find.byType(SubjectListScreen)))
          .read(subjectsRevisionProvider.notifier)
          .state++;
      await tester.pumpAndSettle();

      expect(find.text('Physics'), findsOneWidget);
    });

    testWidgets('displays subject cards with icons', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Biology'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.school), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsWidgets);
    });

    testWidgets('books icon visible in empty state', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.school_outlined), findsOneWidget);
    });

    testWidgets('add subject button in empty state', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Add Subject'), findsWidgets);
    });

    testWidgets('shows timer icon in subject cards', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Chemistry'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.timer), findsOneWidget);
    });

    testWidgets('shows loading indicator while data is loading', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _LoadingNotifier()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SubjectListScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows error state when repository fails', (tester) async {
      final repo = _ErrorSubjectRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('shows retry widget when repository returns Result.failure',
        (tester) async {
      final repo = _ResultFailureSubjectRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No subjects yet'), findsNothing);
    });

    testWidgets('shows subject name in card semantics', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Physics'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Physics'), findsOneWidget);
    });

    testWidgets('shows provider error state', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _FailingNotifier()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SubjectListScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('app bar add button shows selection screen', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();

      expect(find.text('Selection Mock'), findsOneWidget);
    });

    testWidgets('shows practice sessions label on subject card', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Biology'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Practice sessions'), findsOneWidget);
    });

    testWidgets('shows shared session count per subject card (#953)', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Mathematics'));
      box.addSubject(_subject(id: '2', name: 'Physics'));
      final repo = _FakeSubjectRepository(box);
      final sessionRepo = _FakeSessionRepository(
        countsBySubject: const {'1': 2, '2': 1},
      );

      await tester.pumpWidget(_buildTestApp(repo, sessionRepo: sessionRepo));
      await tester.pumpAndSettle();

      expect(find.text('2 sessions'), findsOneWidget);
      expect(find.text('1 session'), findsOneWidget);
      // The single overridden (shared) instance serves every card.
      expect(sessionRepo.getBySubjectCalls, 2);
    });

    testWidgets('session read failure shows error not zero sessions (#953)', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Biology'));
      final repo = _FakeSubjectRepository(box);
      final sessionRepo = _FakeSessionRepository(failOnRead: true);

      await tester.pumpWidget(_buildTestApp(repo, sessionRepo: sessionRepo));
      await tester.pumpAndSettle();

      expect(find.text('Biology'), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Practice sessions'), findsNothing);
      expect(find.text('0 sessions'), findsNothing);
    });

    testWidgets('displays subject code on card when provided', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Math', code: 'MATH101'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('MATH101'), findsOneWidget);
    });

    testWidgets('does not display code when subject code is null', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Physics'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Physics'), findsOneWidget);
    });

    testWidgets('card tap navigates to detail screen', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Chemistry', color: '#9C27B0'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Chemistry'));
      await tester.pumpAndSettle();

      expect(find.text('Detail Mock'), findsOneWidget);
    });

    testWidgets('empty state add subject button navigates to selection', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Add your first subject to begin studying'), findsOneWidget);

      await tester.tap(find.text('Add Subject').last);
      await tester.pumpAndSettle();

      expect(find.text('Selection Mock'), findsOneWidget);
    });

    testWidgets('app bar add button navigates to selection when subjects exist', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Mathematics', color: '#2196F3'));
      box.addSubject(_subject(id: '2', name: 'Physics', color: '#4CAF50'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();

      expect(find.text('Selection Mock'), findsOneWidget);
    });

    testWidgets('navigator pushes subject selection on add tap', (tester) async {
      final observer = TestNavigatorObserver();
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == AppRoutes.subjectSelection),
        isTrue,
      );
    });

    testWidgets('topics icon in app bar navigates to topic list (#1796)',
        (tester) async {
      final observer = TestNavigatorObserver();
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.topic), findsOneWidget);
      await tester.tap(find.byIcon(Icons.topic));
      await tester.pumpAndSettle();

      expect(find.text('Topic List Mock'), findsOneWidget);
      expect(
        observer.pushedRoutes.any((r) => r.settings.name == AppRoutes.topicList),
        isTrue,
      );
      expect(AppRoutes.topicList, '/topic-list');
    });

    testWidgets('navigator pops subject selection on system back', (tester) async {
      final observer = TestNavigatorObserver();
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, hasLength(1));
    });
  });
}
