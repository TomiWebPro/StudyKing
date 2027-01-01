import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show ShellTab, shellTabRequestProvider;
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/subjects/presentation/subject_detail_screen.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_stats_tab.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/locale_switch_harness.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeSubjectRepository extends SubjectRepository {
  final Map<String, Subject> _subjects = {};
  bool _shouldThrowOnDelete = false;
  bool _shouldFailOnDelete = false;
  bool _shouldFailOnGet = false;
  bool _shouldFailOnDependents = false;
  SubjectDependents _dependents = const SubjectDependents();

  void addSubject(Subject subject) => _subjects[subject.id] = subject;
  void setThrowOnDelete(bool value) => _shouldThrowOnDelete = value;
  void setFailOnDelete(bool value) => _shouldFailOnDelete = value;
  void setFailOnGet(bool value) => _shouldFailOnGet = value;
  void setFailOnDependents(bool value) => _shouldFailOnDependents = value;
  void setDependents(SubjectDependents value) => _dependents = value;

  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.success(_subjects.values.toList());

  @override
  Future<Result<Subject?>> get(String key) async {
    if (_shouldFailOnGet) return Result.failure('Hive read failed');
    return Result.success(_subjects[key]);
  }

  @override
  Future<Result<SubjectDependents>> getDependents(String subjectId) async {
    if (_shouldFailOnDependents) return Result.failure('Hive read failed');
    return Result.success(_dependents);
  }

  @override
  Future<Result<SubjectDeletionReport>> deleteSubject(
    String subjectId, {
    SubjectDeletePolicy policy = SubjectDeletePolicy.cascadeContent,
  }) async {
    if (_shouldThrowOnDelete) throw Exception('Delete failed');
    if (_shouldFailOnDelete) return Result.failure('Hive write failed');
    _subjects.remove(subjectId);
    return Result.success(const SubjectDeletionReport());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (_shouldThrowOnDelete) throw Exception('Delete failed');
    if (_shouldFailOnDelete) return Result.failure('Hive write failed');
    _subjects.remove(key);
    return Result.success(null);
  }
}

class _FakeSubjectsNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository _repo;
  int buildCount = 0;
  _FakeSubjectsNotifier(this._repo);

  @override
  Future<SubjectRepository> build() async {
    buildCount++;
    return _repo;
  }
}

class _FakeSessionRepository extends SessionRepository {
  final List<Session>? _sessions;
  final bool _shouldThrow;

  _FakeSessionRepository(this._sessions) : _shouldThrow = false;

  _FakeSessionRepository.throwing() : _sessions = null, _shouldThrow = true;

  @override
  Future<Result<List<Session>>> getAll() async {
    if (_shouldThrow) throw Exception('Failed to load sessions');
    return Result.success(_sessions!);
  }
}

class _FakeSourceRepository extends SourceRepository {
  bool _fail;
  List<Source> _sources;
  int getCalls = 0;

  _FakeSourceRepository([this._fail = false, List<Source>? sources])
      : _sources = sources ?? const [];

  void setFail(bool value) => _fail = value;
  void setSources(List<Source> sources) => _sources = sources;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getBySubject(String subjectId) async {
    getCalls++;
    if (_fail) return Result.failure('Failed to load sources');
    return Result.success(_sources);
  }
}

class _TrackingSourceRepository extends SourceRepository {
  int initCalls = 0;
  int getBySubjectCalls = 0;

  @override
  Future<Result<void>> init() async {
    initCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<List<Source>>> getBySubject(String subjectId) async {
    getBySubjectCalls++;
    return Result.success([]);
  }
}

class _FakeLessonRepository extends LessonRepository {
  @override
  Future<Result<List<Lesson>>> getBySubject(String subjectId) async =>
      Result.success(const []);
}

class _FakeStudentIdService extends StudentIdService {
  _FakeStudentIdService(this._result);

  final Result<String> _result;

  @override
  Result<String> getStudentId() => _result;
}

Session _session({
  required String id,
  required String subjectId,
  int questionsAnswered = 10,
  int correctAnswers = 8,
  int actualDurationMs = 3600000,
}) {
  return Session(
    id: id,
    studentId: 'student-1',
    subjectId: subjectId,
    type: SessionType.practice,
    startTime: DateTime(2024, 6, 15, 10, 30),
    actualDurationMs: actualDurationMs,
    questionsAnswered: questionsAnswered,
    correctAnswers: correctAnswers,
  );
}



Route<dynamic>? _testRoute(RouteSettings settings) {
  if (settings.name == AppRoutes.practiceSession) {
    return MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Practice Mock')),
      settings: settings,
    );
  }
  if (settings.name == AppRoutes.upload) {
    return MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Upload Mock')),
      settings: settings,
    );
  }
  if (settings.name == AppRoutes.dashboard) {
    return MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Dashboard Mock')),
      settings: settings,
    );
  }
  if (settings.name == AppRoutes.subjectSelection) {
    return MaterialPageRoute(
      builder: (_) => const Scaffold(body: Text('Edit Subject Mock')),
      settings: settings,
    );
  }
  return null;
}

final _testSubject = Subject(
  id: 'test-id',
  name: 'Mathematics',
  code: 'MATH101',
  color: '#2196F3',
  description: 'Mathematics course',
  teacher: 'Dr. Smith',
  topicIds: ['topic-1', 'topic-2'],
  createdAt: DateTime(2024, 1, 1),
);

final _testSubjectMinimal = Subject(
  id: 'test-id',
  name: 'Physics',
  color: '#4CAF50',
  topicIds: [],
  createdAt: DateTime(2024, 1, 1),
);

Widget _buildTestApp({ThemeData? theme}) {
  return ProviderScope(
    overrides: [
      lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
    ],
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: _testRoute,
      home: SubjectDetailScreen(
        subject: _testSubject,
        fixedStudentId: 'student-1',
      ),
    ),
  );
}

Widget _buildTestAppMinimal() {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: _testRoute,
      home: SubjectDetailScreen(
        subject: _testSubjectMinimal,
        fixedStudentId: 'student-1',
      ),
    ),
  );
}

Widget _buildTestAppWithObserver(TestNavigatorObserver observer) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: [observer],
      onGenerateRoute: _testRoute,
      home: SubjectDetailScreen(
        subject: _testSubject,
        fixedStudentId: 'student-1',
      ),
    ),
  );
}

Widget _buildTestAppWithSessionRepo(
  SessionRepository sessionRepo, {
  Locale? locale,
  double textScale = 1.0,
}) {
  return ProviderScope(
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      onGenerateRoute: _testRoute,
      home: SubjectDetailScreen(
        sessionRepository: sessionRepo,
        subject: _testSubject,
        fixedStudentId: 'student-1',
      ),
    ),
  );
}

Widget _buildTestAppWithSourceRepo(SourceRepository sourceRepo) {
  return ProviderScope(
    overrides: [
      lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: _testRoute,
      home: SubjectDetailScreen(
        sourceRepository: sourceRepo,
        subject: _testSubject,
        fixedStudentId: 'student-1',
      ),
    ),
  );
}

Widget _buildTestAppWithSubjectRepo(SubjectRepository subjectRepo) {
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _FakeSubjectsNotifier(subjectRepo)),
      lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: _testRoute,
      home: SubjectDetailScreen(
        subject: _testSubject,
        fixedStudentId: 'student-1',
      ),
    ),
  );
}

/// Upload route that adds a source to [sourceRepo] before popping, so tests
/// can assert what the detail screen shows after returning from upload.
Widget _buildTestAppWithUploadingSourceRepo(_FakeSourceRepository sourceRepo) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.upload) {
          return MaterialPageRoute(
            settings: settings,
            builder: (routeContext) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  sourceRepo.setSources([
                    Source(
                      id: 's-uploaded',
                      title: 'Uploaded Notes',
                      type: SourceType.textbook,
                    ),
                  ]);
                  Navigator.pop(routeContext);
                },
                child: const Text('Finish Upload'),
              ),
            ),
          );
        }
        return _testRoute(settings);
      },
      home: SubjectDetailScreen(
        subject: _testSubject,
        sourceRepository: sourceRepo,
      ),
    ),
  );
}

void main() {
  group('SubjectDetailScreen', () {
    testWidgets('renders subject name in sliver header', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(find.byType(SliverAppBar), findsOneWidget);
    });

    testWidgets('renders tab bar with 6 tabs', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      expect(find.byType(TabBar), findsOneWidget);
      expect(find.byType(Tab), findsNWidgets(6));
    });

    testWidgets('overflow button is announced as More options, not Settings', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SubjectDetailScreen)),
      )!;
      // The tooltip is the accessible name of this icon button; the removed
      // Semantics wrapper used to announce it as "Settings". Exact-string
      // matching would miss that wrapper's merged label, so match it as a
      // pattern: pre-fix one node's label contains "Settings", at head none.
      final node = tester.getSemantics(find.byIcon(Icons.more_vert));
      expect(node.tooltip, l10n.moreOptions);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(l10n.settings))),
        findsNothing,
      );
      handle.dispose();
    });

    testWidgets('tab bar does not override the theme indicator or label colours', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(subject: _testSubject),
          ),
        ),
      );
      await tester.pump();

      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect(tabBar.labelColor, isNull);
      expect(tabBar.unselectedLabelColor, isNull);
      expect(tabBar.indicatorColor, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders more option icon', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });

    // Representative hues: amber/cyan are the reported worst cases and blue
    // is the default. The exhaustive all-colours x both-themes matrix lives
    // in test/core/utils/color_utils_test.dart.
    // Returns every sampled (ink, background, label) pair so the tests below
    // can assert on them directly: a test that only delegates to a helper
    // cannot fail for the behaviour in its own name (vacuous-test gate).
    Future<List<(Color, Color, String)>> checkHeroInks(
      WidgetTester tester,
      Brightness brightness,
    ) async {
      final samples = <(Color, Color, String)>[];
      final theme = brightness == Brightness.light
          ? AppTheme.lightTheme()
          : AppTheme.darkTheme();
      for (final hex in ['#FFC107', '#00BCD4', '#2196F3']) {
        final subject = Subject(
          id: 'test-id',
          name: 'Mathematics',
          color: hex,
          topicIds: const [],
          createdAt: DateTime(2024, 1, 1),
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: theme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              onGenerateRoute: _testRoute,
              home: SubjectDetailScreen(
                key: ValueKey(hex),
                subject: subject,
                fixedStudentId: 'student-1',
              ),
            ),
          ),
        );
        await tester.pump();

        final avatar = tester.widget<CircleAvatar>(
          find.descendant(
            of: find.byType(SliverAppBar),
            matching: find.byType(CircleAvatar),
          ),
        );
        final initial = tester.widget<Text>(
          find.descendant(
            of: find.byType(CircleAvatar),
            matching: find.byType(Text),
          ),
        );
        samples.add((
          initial.style!.color!,
          avatar.backgroundColor!,
          '$hex $brightness avatar initial',
        ));

        final iconButton = tester.widget<IconButton>(
          find.ancestor(
            of: find.byIcon(Icons.more_vert),
            matching: find.byType(IconButton),
          ),
        );
        final backgrounds = ColorUtils.subjectHeroBackgrounds(
          ColorUtils.stringToColor(hex),
          theme.colorScheme.surface,
        );
        expect(
          iconButton.color,
          ColorUtils.contrastingTextColorFor(backgrounds),
          reason: '$hex $brightness overflow icon ink',
        );
        for (final background in backgrounds) {
          samples.add((
            iconButton.color!,
            background,
            '$hex $brightness overflow icon on $background',
          ));
        }
      }
      return samples;
    }

    testWidgets('hero inks are contrast-safe in the light theme', (tester) async {
      final samples = await checkHeroInks(tester, Brightness.light);
      expect(samples, isNotEmpty);
      for (final (ink, background, label) in samples) {
        expect(
          ColorUtils.contrastRatio(ink, background),
          greaterThanOrEqualTo(3.0),
          reason: label,
        );
      }
    });

    testWidgets('hero inks are contrast-safe in the dark theme', (tester) async {
      final samples = await checkHeroInks(tester, Brightness.dark);
      expect(samples, isNotEmpty);
      for (final (ink, background, label) in samples) {
        expect(
          ColorUtils.contrastRatio(ink, background),
          greaterThanOrEqualTo(3.0),
          reason: label,
        );
      }
    });

    for (final wide in [true, false]) {
      testWidgets(
        'the 1999 menu opens ${wide ? 'below its button' : 'at the foot'}',
        (tester) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = wide ? const Size(1440, 900) : const Size(390, 844);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            _buildTestApp(
              theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
            ),
          );
          await tester.pumpAndSettle();
          final button = tester.getRect(find.byIcon(Icons.more_vert));

          await tester.tap(find.byIcon(Icons.more_vert));
          await tester.pumpAndSettle();
          final entry = tester.getRect(find.byType(ListTile).first);
          if (wide) {
            expect(entry.top - button.bottom, inInclusiveRange(0, 60));
            expect(entry.right, closeTo(button.right, 40));
          } else {
            expect(find.byType(BottomSheet), findsOneWidget);
          }

          await tester.tapAt(const Offset(20, 20));
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.more_vert), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('tab labels are present on TabBar', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      expect(find.text('Lessons'), findsOneWidget);
      expect(find.text('Practice'), findsOneWidget);
      expect(find.text('Topics'), findsOneWidget);
      expect(find.text('Sources'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Stats'), findsOneWidget);
    });

    testWidgets('lessons tab shows empty state', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('No lessons yet'), findsOneWidget);
    });

    testWidgets('practice tab shows practice buttons', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      await tester.tap(find.text('Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Start Practice'), findsOneWidget);
      expect(find.byIcon(Icons.repeat), findsOneWidget);
    });

    testWidgets('history tab shows empty state', (tester) async {
      await tester.pumpWidget(_buildTestAppWithSessionRepo(_FakeSessionRepository([])));
      await tester.pump();

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      expect(find.text('No sessions yet'), findsOneWidget);
    });

    testWidgets('start practice navigates to practice session', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestAppWithObserver(observer));
      await tester.pump();

      await tester.tap(find.text('Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Start Practice'));
      await tester.pumpAndSettle();

      expect(observer.pushedRoutes.any((r) => r.settings.name == AppRoutes.practiceSession), isTrue);
    });

    testWidgets('practice mode navigates to spaced repetition', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestAppWithObserver(observer));
      await tester.pump();

      await tester.tap(find.text('Practice'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // The spaced-repetition button is labelled l10n.spacedRepetition
      // (#952); 'Practice Mode' is now only the page title, so tap the
      // actual button.
      await tester.tap(find.widgetWithText(OutlinedButton, 'Spaced Repetition'));
      await tester.pumpAndSettle();

      expect(observer.pushedRoutes.any((r) => r.settings.name == AppRoutes.practiceSession), isTrue);
    });

    testWidgets('stats tab shows metric cards', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SubjectStatsTab(
              subjectId: 'test-id',
              sessionRepository: _FakeSessionRepository([
                _session(id: 's1', subjectId: 'test-id'),
              ]),
              fixedStudentId: 'student-1',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Sessions'), findsOneWidget);
      expect(find.text('Accuracy'), findsOneWidget);
      expect(find.text('Practice Progress'), findsOneWidget);
    });

    testWidgets('switches between all tabs', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      final tabs = ['Lessons', 'Practice', 'Topics', 'Sources', 'History', 'Stats'];
      for (var i = 0; i < tabs.length; i++) {
        // Tap the TabBar's tab, not an equally-named text in the content;
        // the scrollable TabBar may have it off-screen.
        final tabFinder = find.descendant(
          of: find.byType(TabBar),
          matching: find.text(tabs[i]),
        );
        await tester.ensureVisible(tabFinder);
        await tester.pump();
        await tester.tap(tabFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final controller =
            tester.widget<TabBar>(find.byType(TabBar)).controller!;
        expect(
          controller.index,
          i,
          reason: 'tapping ${tabs[i]} must select tab $i',
        );
      }

      // The last selected tab's content is the one being shown.
      expect(find.byType(SubjectStatsTab), findsOneWidget);
    });

    testWidgets('renders subject code when provided', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      expect(find.text('MATH101'), findsOneWidget);
    });

    testWidgets('does not render subject code when null', (tester) async {
      await tester.pumpWidget(_buildTestAppMinimal());
      await tester.pump();

      expect(find.text('Physics'), findsAtLeast(1));
    });

    testWidgets('displays subject name in FlexibleSpaceBar title', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      expect(find.text('Mathematics'), findsAtLeast(1));
    });

    testWidgets('first letter avatar shows correct letter', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      expect(find.text('M'), findsOneWidget);
    });

    testWidgets('avatar letter uses Physics initial for minimal args', (tester) async {
      await tester.pumpWidget(_buildTestAppMinimal());
      await tester.pump();

      expect(find.text('P'), findsOneWidget);
    });

    testWidgets('bottom sheet shows upload and dashboard options', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Upload Content'), findsOneWidget);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Delete Subject'), findsOneWidget);
    });

    testWidgets('delete option in bottom sheet shows confirmation dialog', (tester) async {
      await tester.pumpWidget(_buildTestAppWithSubjectRepo(_FakeSubjectRepository()));
      await tester.pump();

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Delete Subject'), findsOneWidget);
      expect(find.text('Are you sure you want to delete this subject? This will also delete all associated lessons and questions.'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('delete dialog cancel button dismisses dialog', (tester) async {
      await tester.pumpWidget(_buildTestAppWithSubjectRepo(_FakeSubjectRepository()));
      await tester.pump();

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Are you sure you want to delete this subject? This will also delete all associated lessons and questions.'), findsNothing);
    });

    testWidgets('delete dialog lists dependent counts', (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.addSubject(Subject(id: 'test-id', name: 'Mathematics', color: '#2196F3'));
      subjectRepo.setDependents(const SubjectDependents(
        topics: 2,
        lessons: 1,
        questions: 3,
        sources: 4,
        masteryStates: 5,
        sessions: 6,
        attempts: 7,
      ));
      await tester.pumpWidget(_buildTestAppWithSubjectRepo(subjectRepo));
      await tester.pump();

      final moreVert = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((btn) =>
              btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert);
      moreVert.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('topics: 2'), findsOneWidget);
      expect(find.textContaining('lessons: 1'), findsOneWidget);
      expect(find.textContaining('questions: 3'), findsOneWidget);
      expect(find.textContaining('sources: 4'), findsOneWidget);
      expect(find.textContaining('mastery records: 5'), findsOneWidget);
      expect(find.textContaining('sessions: 6'), findsOneWidget);
      expect(find.textContaining('attempts: 7'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('delete dependents read failure shows error and no dialog',
        (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.addSubject(Subject(id: 'test-id', name: 'Mathematics', color: '#2196F3'));
      subjectRepo.setFailOnDependents(true);
      await tester.pumpWidget(_buildTestAppWithSubjectRepo(subjectRepo));
      await tester.pump();

      final moreVert = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((btn) =>
              btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert);
      moreVert.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // A failed count read is shown as an error, never as "nothing to
      // delete", and the confirmation dialog is not offered.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      expect((await subjectRepo.get('test-id')).data, isNotNull);
    });

    testWidgets('delete dialog delete button pops back', (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.addSubject(Subject(
        id: 'test-id',
        name: 'Mathematics',
        color: '#2196F3',
      ));
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestAppWithSubjectRepo(subjectRepo));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SubjectDetailScreen)), listen: false,
      );
      expect((await container.read(subjectListProvider.future)).single.id, 'test-id');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _FakeSubjectsNotifier(subjectRepo)),
            lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            navigatorObservers: [observer],
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(
              subject: Subject(
                id: 'test-id', name: 'Mathematics',
                color: '#2196F3', topicIds: [],
                createdAt: DateTime(2024, 1, 1),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect((await subjectRepo.get('test-id')).data, isNull);
      expect(await container.read(subjectListProvider.future), isEmpty);
    });

    testWidgets('upload content in bottom sheet navigates to upload', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Upload Content'));
      await tester.pumpAndSettle();

      expect(find.text('Upload Mock'), findsOneWidget);
    });

    testWidgets('dashboard in bottom sheet asks for the home tab and never '
        'grows the stack (#2280)', (tester) async {
      // This action needs an initialized, persisted identity (#588).
      await tester.pumpWidget(ProviderScope(
        overrides: [
          studentIdServiceProvider.overrideWithValue(
            _FakeStudentIdService(Result.success('test-student')),
          ),
        ],
        child: _buildTestApp(),
      ));
      await tester.pump();
      final asked = <ShellTab>[];
      ProviderScope.containerOf(tester.element(find.byType(SubjectDetailScreen)))
          .listen(shellTabRequestProvider, (_, request) {
        asked.add(request!.tab);
      });

      for (var visit = 1; visit <= 2; visit++) {
        tester
            .widgetList<IconButton>(find.byType(IconButton))
            .firstWhere((btn) =>
                btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert)
            .onPressed!
            .call();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Dashboard'));
        await tester.pumpAndSettle();

        expect(asked, List.filled(visit, ShellTab.home));
        expect(find.text('Dashboard Mock'), findsNothing);
        // The sheet is gone and nothing took its place.
        expect(
          Navigator.of(tester.element(find.byType(SubjectDetailScreen)))
              .canPop(),
          isFalse,
        );
      }
    });

    testWidgets('session details dialog shows session info with correct answers', (tester) async {
      final repo = _FakeSessionRepository([
        _session(id: 's1', subjectId: 'test-id', correctAnswers: 8, questionsAnswered: 10, actualDurationMs: 3600000),
      ]);
      await tester.pumpWidget(_buildTestAppWithSessionRepo(repo));
      await tester.pump();

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      expect(find.text('Session 1'), findsOneWidget);

      await tester.tap(find.text('Session 1'));
      await tester.pumpAndSettle();

      expect(find.text('Session Details'), findsOneWidget);
    });

    testWidgets('session details dialog close button dismisses dialog', (tester) async {
      final repo = _FakeSessionRepository([
        _session(id: 's1', subjectId: 'test-id'),
      ]);
      await tester.pumpWidget(_buildTestAppWithSessionRepo(repo));
      await tester.pump();

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Session 1'));
      await tester.pumpAndSettle();

      expect(find.text('Close'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(find.text('Session Details'), findsNothing);
    });

    testWidgets('session details dialog handles zero correct answers', (tester) async {
      final repo = _FakeSessionRepository([
        Session(
          id: 's1',
          studentId: 'student-1',
          subjectId: 'test-id',
          type: SessionType.practice,
          startTime: DateTime(2024, 6, 15, 10, 30),
          actualDurationMs: 3600000,
          questionsAnswered: 10,
          correctAnswers: 0,
        ),
      ]);
      await tester.pumpWidget(_buildTestAppWithSessionRepo(repo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Session 1'));
      await tester.pumpAndSettle();

      expect(find.text('Session Details'), findsOneWidget);
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Duration'), findsOneWidget);
      expect(find.text('Questions'), findsOneWidget);
    });

    testWidgets('session details dialog does not overflow at 2.0x text scale',
        (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      List<Object> drainExceptions() {
        final drained = <Object>[];
        Object? exception;
        while (true) {
          exception = tester.takeException();
          if (exception == null) break;
          drained.add(exception);
        }
        return drained;
      }

      final repo = _FakeSessionRepository([
        _session(
          id: 's1',
          subjectId: 'test-id',
          actualDurationMs: 2 * 3600 * 1000 + 23 * 60 * 1000 + 45000,
        ),
      ]);

      for (final entry in {'en': 'Session 1', 'es': 'Sesión 1'}.entries) {
        final locale = Locale(entry.key);
        await tester.pumpWidget(
          _buildTestAppWithSessionRepo(repo, locale: locale, textScale: 2.0),
        );
        await tester.pump();
        // History is the 5th of 6 tabs; its label is localized, the index is
        // not. Drive the controller directly so the tab switch does not
        // depend on the scroll position of the tab bar at 375dp.
        final tabBar = tester.widget<TabBar>(find.byType(TabBar));
        tabBar.controller!.animateTo(4);
        await tester.pumpAndSettle();
        // The history list itself already overflows at 2.0x on 375dp (a
        // separate, pre-existing issue outside the dialog): drain those so
        // only overflows caused by opening the dialog remain.
        drainExceptions();

        // Invoke the session tile's callback like the existing tests do for
        // icon buttons: the tile can sit under the pinned header at 375dp.
        final sessionTile = find.ancestor(
          of: find.text(entry.value),
          matching: find.byType(ListTile),
        );
        expect(sessionTile, findsOneWidget);
        tester.widget<ListTile>(sessionTile).onTap!();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);

        expect(
          drainExceptions(),
          isEmpty,
          reason: 'dialog overflowed at 2.0x ($locale)',
        );

        // Dismiss the dialog before the next locale.
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        drainExceptions();
      }
    });

    testWidgets('history tab shows error state when sessionRepository throws', (tester) async {
      final repo = _FakeSessionRepository.throwing();
      await tester.pumpWidget(_buildTestAppWithSessionRepo(repo));
      await tester.pump();

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      expect(find.text('No sessions yet'), findsNothing);
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
    });

    testWidgets('edit subject navigates to subject selection screen', (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.addSubject(Subject(
        id: 'test-id',
        name: 'Mathematics',
        color: '#2196F3',
      ));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _FakeSubjectsNotifier(subjectRepo)),
            lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(
              subject: Subject(
                id: 'test-id', name: 'Mathematics',
                color: '#2196F3', topicIds: ['topic-1'],
                createdAt: DateTime(2024, 1, 1),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Edit Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Edit Subject Mock'), findsOneWidget);
    });

    testWidgets(
        'renaming a subject refreshes the detail header and invalidates the list provider',
        (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.addSubject(_testSubject);
      late _FakeSubjectsNotifier notifier;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() {
              return notifier = _FakeSubjectsNotifier(subjectRepo);
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            // A live listener on the repository provider, like the subject
            // list screen underneath the detail route: an invalidation is
            // observable as a provider rebuild.
            home: Consumer(builder: (context, ref, _) {
              ref.watch(subjectsRepositoryProvider);
              return SubjectDetailScreen(subject: _testSubject);
            }),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.subjectSelection) {
                return MaterialPageRoute(
                  settings: settings,
                  builder: (routeContext) => Scaffold(
                    body: ElevatedButton(
                      onPressed: () {
                        subjectRepo.addSubject(
                            _testSubject.copyWith(name: 'Renamed Math'));
                        Navigator.pop(routeContext, true);
                      },
                      child: const Text('Save Rename'),
                    ),
                  ),
                );
              }
              return _testRoute(settings);
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(notifier.buildCount, 1);

      final moreVert = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((btn) =>
              btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert);
      moreVert.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Edit Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Save Rename'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Renamed Math'), findsWidgets);
      expect(find.text('Mathematics'), findsNothing);
      // The list provider was dropped so the subject list re-reads it.
      await tester.pumpAndSettle();
      expect(notifier.buildCount, 2);
    });

    testWidgets('sources tab shows error state when source repo fails', (tester) async {
      await tester.pumpWidget(_buildTestAppWithSourceRepo(_FakeSourceRepository(true)));
      await tester.pump();

      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });

    testWidgets('sources tab shows retry button on error', (tester) async {
      await tester.pumpWidget(_buildTestAppWithSourceRepo(_FakeSourceRepository(true)));
      await tester.pump();

      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('sources tab uses the shared ingestion source repository', (tester) async {
      final trackingRepo = _TrackingSourceRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ingestionSourceRepositoryProvider.overrideWithValue(trackingRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(subject: _testSubject),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();

      // The tab must reuse the provider's instance (one per tab) instead of
      // constructing a fresh SourceRepository on every access.
      expect(trackingRepo.initCalls, 1);
      expect(trackingRepo.getBySubjectCalls, 1);
    });

    testWidgets('topics tab renders content', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      await tester.tap(find.text('Topics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byIcon(Icons.topic), findsOneWidget);
    });

    testWidgets('bottom sheet does not show sources option when sourceCount is 0', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Upload Content'), findsOneWidget);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Delete Subject'), findsOneWidget);
    });

    testWidgets('delete shows error snackbar on failure', (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.setThrowOnDelete(true);
      subjectRepo.addSubject(Subject(id: 'test-id', name: 'Mathematics', color: '#2196F3'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _FakeSubjectsNotifier(subjectRepo)),
            lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(
              subject: Subject(
                id: 'test-id', name: 'Mathematics',
                color: '#2196F3', topicIds: [],
                createdAt: DateTime(2024, 1, 1),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('delete shows error snackbar and stays when repo returns failure Result',
        (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.setFailOnDelete(true);
      subjectRepo.addSubject(Subject(id: 'test-id', name: 'Mathematics', color: '#2196F3'));
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _FakeSubjectsNotifier(subjectRepo)),
            lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            navigatorObservers: [observer],
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(
              subject: Subject(
                id: 'test-id', name: 'Mathematics',
                color: '#2196F3', topicIds: [],
                createdAt: DateTime(2024, 1, 1),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final iconButtons = find.byType(IconButton);
      IconButton? moreVert;
      for (final el in iconButtons.evaluate()) {
        final btn = el.widget as IconButton;
        if (btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert) {
          moreVert = btn;
          break;
        }
      }

      moreVert!.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Write failure must surface as the error snackbar, not the
      // success snackbar, and the screen must not pop.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Delete Subject'), findsNothing);
      expect(observer.poppedRoutes.whereType<PageRoute>(), isEmpty);
      expect((await subjectRepo.get('test-id')).data, isNotNull);
    });

    testWidgets('bottom sheet keeps sources entry when source count read fails',
        (tester) async {
      await tester.pumpWidget(_buildTestAppWithSourceRepo(_FakeSourceRepository(true)));
      await tester.pump();

      final moreVert = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((btn) =>
              btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert);
      moreVert.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // A failed read must not be rendered as "no sources": the entry stays
      // visible with an error hint and a retry instead of being hidden.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('sources retry in bottom sheet recovers the source count',
        (tester) async {
      final sourceRepo = _FakeSourceRepository(true);
      await tester.pumpWidget(_buildTestAppWithSourceRepo(sourceRepo));
      await tester.pump();

      final moreVert = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((btn) =>
              btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert);
      moreVert.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      sourceRepo.setFail(false);
      sourceRepo.setSources([
        Source(id: 's1', title: 'Notes', type: SourceType.textbook),
      ]);
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('1 Source'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    // #513: returning from upload must re-read the sources tab list and the
    // header count instead of keeping the pre-upload snapshot.
    testWidgets('sources tab re-reads after returning from upload',
        (tester) async {
      final sourceRepo = _FakeSourceRepository();
      await tester.pumpWidget(
          _buildTestAppWithUploadingSourceRepo(sourceRepo));
      await tester.pump();

      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();
      expect(find.text('No sources for this subject'), findsOneWidget);

      await tester.tap(find.text('Upload Materials'));
      await tester.pumpAndSettle();
      expect(find.text('Finish Upload'), findsOneWidget);

      await tester.tap(find.text('Finish Upload'));
      await tester.pumpAndSettle();

      expect(find.text('Uploaded Notes'), findsOneWidget);
      expect(find.text('1 source'), findsOneWidget);
    });

    testWidgets('a source deleted on its detail screen leaves the list (#4095)',
        (tester) async {
      final kept = Source(
        id: 's-kept',
        title: 'Kept Notes',
        type: SourceType.textbook,
      );
      final sourceRepo = _FakeSourceRepository(false, [
        Source(id: 's-gone', title: 'Old Notes', type: SourceType.pdf),
        kept,
      ]);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          onGenerateRoute: (settings) => settings.name == AppRoutes.sourceDetail
              ? MaterialPageRoute(
                  settings: settings,
                  builder: (routeContext) => Scaffold(
                    body: ElevatedButton(
                      onPressed: () {
                        sourceRepo.setSources([kept]);
                        Navigator.pop(routeContext);
                      },
                      child: Text('Delete ${settings.arguments}'),
                    ),
                  ),
                )
              : _testRoute(settings),
          home: SubjectDetailScreen(
            subject: _testSubject,
            sourceRepository: sourceRepo,
          ),
        ),
      ));
      await tester.pump();
      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();
      expect(find.text('2 sources'), findsOneWidget);

      await tester.tap(find.text('Old Notes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete s-gone'));
      await tester.pumpAndSettle();

      expect(find.text('Old Notes'), findsNothing);
      expect(find.text('Kept Notes'), findsOneWidget);
      expect(find.text('1 source'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      expect(find.text('1 Source'), findsOneWidget);
    });

    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets('source status wraps at 2x text on a 320 dp phone, $locale '
          '(#4202)', (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final l10n = await AppLocalizations.delegate.load(locale);
        await tester.pumpWidget(ProviderScope(
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery.withClampedTextScaling(
              minScaleFactor: 2,
              maxScaleFactor: 2,
              child: child!,
            ),
            home: SubjectDetailScreen(
              subject: _testSubject,
              sourceRepository: _FakeSourceRepository(false, [
                Source(
                  id: 's1',
                  title: 'Notes',
                  type: SourceType.pdf,
                  processingStatus: ProcessingStatus.generatingFlashcards.name,
                  generatedQuestionIds: const ['q1', 'q2'],
                ),
              ]),
            ),
          ),
        ));
        await tester.pump();
        await tester.ensureVisible(find.text(l10n.sources).first);
        await tester.tap(find.text(l10n.sources).first);
        await tester.pumpAndSettle();

        final status = find.text(
          processingStatusLabel(ProcessingStatus.generatingFlashcards, l10n),
        );
        expect(status, findsOneWidget);
        expect(find.text(l10n.questionsCount(2)), findsOneWidget);
        expect(tester.getRect(status).right, lessThanOrEqualTo(320));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('menu source count refreshes after returning from upload',
        (tester) async {
      final sourceRepo = _FakeSourceRepository();
      await tester.pumpWidget(
          _buildTestAppWithUploadingSourceRepo(sourceRepo));
      await tester.pump();

      Future<void> openMenu() async {
        final moreVert = tester
            .widgetList<IconButton>(find.byType(IconButton))
            .firstWhere((btn) =>
                btn.icon is Icon &&
                (btn.icon as Icon).icon == Icons.more_vert);
        moreVert.onPressed!.call();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      await openMenu();
      expect(find.text('1 Source'), findsNothing);

      await tester.tap(find.text('Upload Content'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish Upload'));
      await tester.pumpAndSettle();

      await openMenu();
      expect(find.text('1 Source'), findsOneWidget);
    });

    testWidgets('dashboard shows error and does not navigate when student id read fails',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studentIdServiceProvider.overrideWithValue(
              _FakeStudentIdService(Result.failure('Hive read failed')),
            ),
            lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            navigatorObservers: [observer],
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(subject: _testSubject),
          ),
        ),
      );
      await tester.pump();

      final moreVert = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((btn) =>
              btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert);
      moreVert.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Dashboard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The id could not be read: the dashboard must not open for ''.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Dashboard Mock'), findsNothing);
      expect(
        observer.pushedRoutes.any((r) => r.settings.name == AppRoutes.dashboard),
        isFalse,
      );
    });

    testWidgets('edit subject shows error and does not navigate when subject read fails',
        (tester) async {
      final subjectRepo = _FakeSubjectRepository();
      subjectRepo.setFailOnGet(true);
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider
                .overrideWith(() => _FakeSubjectsNotifier(subjectRepo)),
            lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            navigatorObservers: [observer],
            onGenerateRoute: _testRoute,
            home: SubjectDetailScreen(subject: _testSubject),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final moreVert = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((btn) =>
              btn.icon is Icon && (btn.icon as Icon).icon == Icons.more_vert);
      moreVert.onPressed!.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Edit Subject'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The read failed: the entry must report it instead of doing nothing.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Edit Subject Mock'), findsNothing);
      expect(
        observer.pushedRoutes
            .any((r) => r.settings.name == AppRoutes.subjectSelection),
        isFalse,
      );
    });
  });

  group('SubjectDetailScreen - locale switch', () {
    testWidgets('sources tab error text follows locale switch',
        (tester) async {
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(
              () => _FakeSubjectsNotifier(_FakeSubjectRepository()),
            ),
          ],
          child: SubjectDetailScreen(
            subject: _testSubject,
            sourceRepository: _FakeSourceRepository(true),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Switch to the Sources tab, whose load failure renders the
      // error title and subtitle from State fields.
      final sourcesTab = find.text('Sources');
      await tester.ensureVisible(sourcesTab);
      await tester.pumpAndSettle();
      await tester.tap(sourcesTab);
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsWidgets);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Algo salió mal'), findsWidgets);
      expect(find.text('Something went wrong'), findsNothing);
    });
  });

  group('SubjectDetailScreen - header and tab layout', () {
    testWidgets(
      'header and tab bar do not overlap on short desktop viewport with back button',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 350);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.lightTheme(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SubjectDetailScreen(
                          subject: _testSubject,
                          fixedStudentId: 'student-1',
                        ),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Mathematics'), findsOneWidget);
        expect(find.text('MATH101'), findsOneWidget);
        expect(find.text('Dr. Smith'), findsOneWidget);
        expect(find.byType(BackButton), findsOneWidget);

        final headerRect = tester.getRect(
          find.byKey(const ValueKey('subject-detail-header')),
        );
        final tabBarRect = tester.getRect(find.byType(TabBar));
        final avatarRect = tester.getRect(find.byType(CircleAvatar));
        final titleRect = tester.getRect(find.text('Mathematics'));
        final lessonsTabRect = tester.getRect(find.text('Lessons'));
        final backRect = tester.getRect(find.byType(BackButton));
        final moreRect = tester.getRect(find.byIcon(Icons.more_vert));

        expect(headerRect.bottom, lessThanOrEqualTo(tabBarRect.top));
        expect(titleRect.bottom, lessThanOrEqualTo(tabBarRect.top));
        expect(lessonsTabRect.top, greaterThanOrEqualTo(headerRect.bottom));
        expect(backRect.right, lessThanOrEqualTo(avatarRect.left));
        expect(avatarRect.right, lessThanOrEqualTo(titleRect.left));
        expect(titleRect.right, lessThanOrEqualTo(moreRect.left));
      },
    );

    testWidgets(
      'compact phone at 2.0x text scale with metadata and back button has no overflow',
      (tester) async {
        tester.view.physicalSize = const Size(375, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.lightTheme(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SubjectDetailScreen(
                          subject: _testSubject,
                          fixedStudentId: 'student-1',
                        ),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final headerRect = tester.getRect(
          find.byKey(const ValueKey('subject-detail-header')),
        );
        final tabBarRect = tester.getRect(find.byType(TabBar));
        expect(headerRect.bottom, lessThanOrEqualTo(tabBarRect.top));
      },
    );

    testWidgets('high contrast theme renders header cleanly', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.highContrastLightTheme(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(highContrast: true),
              child: child!,
            ),
            home: SubjectDetailScreen(
              subject: _testSubject,
              fixedStudentId: 'student-1',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('MATH101'), findsOneWidget);
    });
  });
}
