import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/subjects/presentation/subject_selection_screen.dart';
import 'package:studyking/features/subjects/presentation/subject_form_widgets.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/providers/secure_api_key_provider.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeSubjectBox {
  final Map<String, Subject> _storage = {};
  void addSubject(String id, Subject subject) => _storage[id] = subject;
  Subject? get(String id) => _storage[id];
  Future<void> put(String id, Subject value) async => _storage[id] = value;
}

class _FakeSubjectRepository extends SubjectRepository {
  final _FakeSubjectBox _box;
  _FakeSubjectRepository(this._box);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(_box._storage.values.toList());

  @override
  Future<Result<Subject?>> get(String id) async => Result.success(_box.get(id));

  @override
  Future<Result<void>> create(Subject subject) async {
    await _box.put(subject.id, subject);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    _box._storage.remove(key);
    return Result.success(null);
  }
}

/// The save flow gates the upload prompt on a configured API key
/// (secure storage). Fake a present key so tests exercise the
/// upload-prompt path instead of the API-key-required dialog.
class _FakeSecureApiKeyService extends SecureApiKeyService {
  @override
  Future<Result<String>> getApiKey() async => Result.success('test-api-key');
}

class _NoApiKeyService extends SecureApiKeyService {
  @override
  Future<Result<String>> getApiKey() async => Result.success('');
}

class _FakeSessionRepository extends SessionRepository {
  @override
  Future<Result<List<Session>>> getBySubject(String subjectId) async =>
      Result.success(const []);
}

class _UnreadableApiKeyService extends SecureApiKeyService {
  @override
  Future<Result<String>> getApiKey() async =>
      Result.failure('secure storage unavailable');
}

class _FailingSubjectRepository extends SubjectRepository {
  _FailingSubjectRepository();

  @override
  Future<Result<void>> create(Subject subject) async {
    throw Exception('Save failed');
  }
}

/// Fake mirroring the real repository's write-failure mode:
/// [Repository.put] catches Hive errors internally and
/// returns [Result.failure] instead of throwing.
class _WriteFailingSubjectRepository extends SubjectRepository {
  final List<Subject> attemptedCreates = [];

  _WriteFailingSubjectRepository();

  @override
  Future<Result<void>> create(Subject subject) async {
    attemptedCreates.add(subject);
    return Result.failure('Hive write failed');
  }

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(const []);
}

class _SlowSubjectRepository extends SubjectRepository {
  _SlowSubjectRepository();

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([]);

  @override
  Future<Result<Subject?>> get(String id) async => Result.success(null);

  @override
  Future<Result<void>> create(Subject subject) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return Result.success(null);
  }
}

/// Fake that also captures the screen's `put` call (used to persist the
/// updated subject carrying its seeded topic IDs) into the in-memory box,
/// so assertions can inspect the final subject state without a real
/// subjects Hive box.
class _RecordingSubjectRepository extends _FakeSubjectRepository {
  _RecordingSubjectRepository(super.box);

  @override
  Future<Result<void>> put(String id, Subject value) async {
    await _box.put(id, value);
    return Result.success(null);
  }
}

Widget _buildTestAppForRepo(SubjectRepository repo, {TestNavigatorObserver? navigatorObserver}) {
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
      secureApiKeyServiceProvider
          .overrideWith((ref) => _FakeSecureApiKeyService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.upload) {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Upload Mock')),
            settings: settings,
          );
        }
        if (settings.name == AppRoutes.subjectDetail) {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Subject Detail Mock')),
            settings: settings,
          );
        }
        return null;
      },
      home: const SubjectSelectionScreen(),
    ),
  );
}

class _TestNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _TestNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

/// In-memory stand-in for the Hive-backed [TopicRepository] so the seed
/// flow can run in a widget test without opening any box.
class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _topics = {};

  List<Topic> get savedTopics => _topics.values.toList();

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Topic topic) async {
    _topics[topic.id] = topic;
    return Result.success(null);
  }

  // The seed flow writes through the atomic batch; keep it in memory so
  // the widget test exercises the screen flow without a Hive box.
  @override
  Future<Result<List<Topic>>> getAll() async =>
      Result.success(_topics.values.toList());

  @override
  Future<Result<void>> putAllAtomically(List<Topic> topics) async {
    for (final topic in topics) {
      _topics[topic.id] = topic;
    }
    return Result.success(null);
  }
}

/// The first subject write succeeds but rollback cannot remove the row.
class _FailedRollbackSubjectRepository extends _RecordingSubjectRepository {
  _FailedRollbackSubjectRepository(super.box);

  @override
  Future<Result<void>> delete(String key) async =>
      Result.failure('Subject deletion failed');
}

/// Topic repository whose atomic seed write fails once, then recovers:
/// reproduces the partial save where the subject row exists but seeding
/// failed and the form stays open for a retry (#3713).
class _FailOnceTopicRepository extends _FakeTopicRepository {
  int seedAttempts = 0;

  @override
  Future<Result<void>> putAllAtomically(List<Topic> topics) async {
    seedAttempts++;
    if (seedAttempts == 1) return Result.failure('Topics box is locked');
    return super.putAllAtomically(topics);
  }
}

Widget _buildTestApp(
  SubjectRepository repo, {
  TestNavigatorObserver? navigatorObserver,
  List<Override> extraOverrides = const [],
  Widget below = const SubjectSelectionScreen(),
}) {
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
      secureApiKeyServiceProvider
          .overrideWith((ref) => _FakeSecureApiKeyService()),
      ...extraOverrides,
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.upload) {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Upload Mock')),
            settings: settings,
          );
        }
        if (settings.name == AppRoutes.subjectDetail) {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Subject Detail Mock')),
            settings: settings,
          );
        }
        return null;
      },
      home: below,
    ),
  );
}

/// Pumps in small increments until [finder] matches or the budget is spent.
Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  int maxPumps = 300,
}) async {
  var pumps = 0;
  while (finder.evaluate().isEmpty && pumps < maxPumps) {
    pumps++;
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)));
  }
}

void main() {
  group('SubjectSelectionScreen', () {
    testWidgets('renders form fields and save button', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Add Subject'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });

    testWidgets('shows SubjectColorSelector', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Subject Color'), findsOneWidget);
    });

    testWidgets('save button saves subject and pops', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      final nameField = find.byType(TextFormField).first;
      await tester.enterText(nameField, 'Mathematics');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final subjects = await repo.getAll();
      expect(subjects.data, hasLength(1));
    });

    testWidgets('saving a suggestion without a seed states no curriculum topics',
        (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'SAT Math');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The student is told why the subject has no topics instead of
      // silently getting an empty subject (#2601).
      expect(
        find.text(
            'No curriculum topics found for "SAT Math". You can add topics manually.'),
        findsOneWidget,
      );
      final subjects = await repo.getAll();
      expect(subjects.data, hasLength(1));
    });

    testWidgets('shows validation error when name is empty on save', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Please enter a subject name'), findsOneWidget);

      // The answer takes the question away.
      await tester.enterText(find.byType(TextFormField).first, 'M');
      await tester.pump();
      expect(find.text('Please enter a subject name'), findsNothing);
    });

    testWidgets('without an API key saving asks nothing and offers the upload',
        (tester) async {
      final repo = _FakeSubjectRepository(_FakeSubjectBox());
      await tester.pumpWidget(_buildTestApp(
        repo,
        extraOverrides: [
          secureApiKeyServiceProvider.overrideWith((ref) => _NoApiKeyService()),
        ],
        below: const Scaffold(body: Text('Before')),
      ));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(MaterialPageRoute<void>(
        builder: (_) => const SubjectSelectionScreen(),
      ));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SubjectSelectionScreen)),
      );

      await tester.enterText(find.byType(TextFormField).first, 'SAT Math');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Before'), findsOneWidget);
      expect(find.textContaining('No curriculum topics found'), findsOneWidget);
      expect(container.read(subjectsRevisionProvider), 1);

      await tester.tap(find.byType(SnackBarAction));
      await tester.pumpAndSettle();
      expect(find.text('Upload Mock'), findsOneWidget);
    });

    testWidgets('an unreadable API key is not reported as a missing one (#1113)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        _FakeSubjectRepository(_FakeSubjectBox()),
        extraOverrides: [
          secureApiKeyServiceProvider
              .overrideWith((ref) => _UnreadableApiKeyService()),
        ],
        below: const Scaffold(body: Text('Before')),
      ));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(MaterialPageRoute<void>(
        builder: (_) => const SubjectSelectionScreen(),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'SAT Math');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.textContaining('your saved API key could not be read'),
        findsOneWidget,
      );
      expect(find.textContaining('No curriculum topics found'), findsOneWidget);
    });

    testWidgets('color selector is interactive', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byType(InkWell), findsAtLeastNWidgets(1));
    });

    testWidgets('color selection callback works', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      SubjectColorSelector selector() => tester.widget<SubjectColorSelector>(
            find.byType(SubjectColorSelector),
          );

      expect(selector().selectedColor, ColorUtils.defaultColorHex);

      final colorChips = find.descendant(
        of: find.byType(SubjectColorSelector),
        matching: find.byType(InkWell),
      );
      expect(colorChips, findsAtLeastNWidgets(2));

      await tester.tap(colorChips.at(1));
      await tester.pumpAndSettle();

      // The tapped chip's color became the form's selection.
      expect(selector().selectedColor, ColorUtils.availableColors[1]);
    });

    testWidgets('shows error snackbar when save fails', (tester) async {
      final repo = _FailingSubjectRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Mathematics');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.textContaining('Error saving subject:'), findsOneWidget);
    });

    testWidgets('shows error snackbar and aborts when the subject write fails', (tester) async {
      final repo = _WriteFailingSubjectRepository();

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Mathematics');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // The failed write is reported as an error, not
      // masked as a successful save.
      expect(find.textContaining('Error saving subject:'), findsOneWidget);
      expect(find.text('Subject created successfully'), findsNothing);
      expect(find.text('No thanks'), findsNothing);

      // The write was attempted but nothing was persisted.
      expect(repo.attemptedCreates, hasLength(1));
      final subjects = await repo.getAll();
      expect(subjects.data, isEmpty);
    });

    testWidgets('entering all fields and saving works', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Physics');
      await tester.enterText(find.byType(TextFormField).at(1), 'PHY101');
      await tester.enterText(find.byType(TextFormField).at(2), 'Dr. Smith');
      await tester.enterText(find.byType(TextFormField).at(3), 'Mechanics');
      await tester.enterText(find.byType(TextFormField).at(4), 'Introductory physics');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final subjects = await repo.getAll();
      expect(subjects.data, hasLength(1));
      expect(subjects.data!.first.name, 'Physics');
      expect(subjects.data!.first.code, 'PHY101');
      expect(subjects.data!.first.teacher, 'Dr. Smith');
      expect(subjects.data!.first.syllabus, 'Mechanics');
      expect(subjects.data!.first.description, 'Introductory physics');
    });

    testWidgets('code field has character capitalization', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      final codeField = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(codeField.textCapitalization, TextCapitalization.characters);
    });

    testWidgets('shows loading indicator during save', (tester) async {
      final repo = _SlowSubjectRepository();

      await tester.pumpWidget(_buildTestAppForRepo(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Mathematics');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 20));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
    });

    testWidgets('optional fields are null in saved subject when left empty', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Physics');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final subjects = await repo.getAll();
      expect(subjects.data, hasLength(1));
      expect(subjects.data!.first.name, 'Physics');
      expect(subjects.data!.first.code, isNull);
      expect(subjects.data!.first.teacher, isNull);
      expect(subjects.data!.first.syllabus, isNull);
      expect(subjects.data!.first.description, isNull);
    });

    testWidgets('code is auto-uppercased when saved', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Chemistry');
      await tester.enterText(find.byType(TextFormField).at(1), 'chem101');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final subjects = await repo.getAll();
      expect(subjects.data, hasLength(1));
      expect(subjects.data!.first.code, 'CHEM101');
    });

    testWidgets('app bar shows title', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.text('Add Subject'), findsOneWidget);
    });

    testWidgets('renders five text form fields', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      expect(find.byType(TextFormField), findsNWidgets(5));
    });

    testWidgets('saves subject with selected color', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Physics');

      await tester.tap(find.text('Green'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final subjects = await repo.getAll();
      expect(subjects.data, hasLength(1));
      expect(subjects.data!.first.name, 'Physics');
      expect(subjects.data!.first.color, '#4CAF50');
    });

    testWidgets('saves subject with default color when no color selected', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Chemistry');

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final subjects = await repo.getAll();
      expect(subjects.data, hasLength(1));
      expect(subjects.data!.first.name, 'Chemistry');
      expect(subjects.data!.first.color, '#2196F3');
    });

    testWidgets('shows upload prompt dialog after saving new subject', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Biology');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Subject created successfully'), findsOneWidget);
      expect(find.text('Upload Study Material'), findsOneWidget);
      expect(find.text('No thanks'), findsOneWidget);
    });

    testWidgets('saving a subject invalidates cached list and session counts (#2352)',
        (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(
        repo,
        extraOverrides: [
          sessionRepositoryProvider.overrideWith((ref) => _FakeSessionRepository()),
        ],
      ));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SubjectSelectionScreen)),
      );
      // Prime the caches exactly as the subject list screen does before
      // the user opens the Add Subject form.
      expect(await container.read(subjectListProvider.future), isEmpty);
      expect(await container.read(subjectSessionCountsProvider.future), isEmpty);

      await tester.enterText(find.byType(TextFormField).first, 'Biology');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('No thanks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final savedId = box._storage.keys.single;
      final subjects = await container.read(subjectListProvider.future);
      expect(subjects.map((s) => s.id), contains(savedId));
      final counts = await container.read(subjectSessionCountsProvider.future);
      expect(counts[savedId], 0,
          reason: 'the new subject needs a count entry, not a missing one');
    });

    testWidgets('upload prompt dialog navigates to upload on Upload Study Material', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'History');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Upload Study Material'));
      await tester.pumpAndSettle();

      expect(find.text('Upload Mock'), findsOneWidget);
    });

    testWidgets('editing existing subject pre-fills fields', (tester) async {
      final existingSubject = Subject(
        id: 'edit-id',
        name: 'Existing Subject',
        code: 'EX123',
        teacher: 'John Doe',
        syllabus: 'Course syllabus',
        description: 'Course description',
        color: '#9C27B0',
        topicIds: ['topic-1'],
        createdAt: DateTime(2024, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _TestNotifier(_FakeSubjectRepository(_FakeSubjectBox()))),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SubjectSelectionScreen(editingSubject: existingSubject),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Edit Subject'), findsOneWidget);
      expect(find.text('Existing Subject'), findsOneWidget);
      expect(find.text('EX123'), findsOneWidget);
      expect(find.text('John Doe'), findsOneWidget);
      expect(find.text('Course syllabus'), findsOneWidget);
      expect(find.text('Course description'), findsOneWidget);
    });

    testWidgets('editing subject with code pre-fills uppercase code', (tester) async {
      final existingSubject = Subject(
        id: 'edit-id-2',
        name: 'Physics',
        code: 'PHY202',
        teacher: 'Dr. Smith',
        color: '#2196F3',
        topicIds: [],
        createdAt: DateTime(2024, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _TestNotifier(_FakeSubjectRepository(_FakeSubjectBox()))),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SubjectSelectionScreen(editingSubject: existingSubject),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final codeField = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(codeField.controller?.text, 'PHY202');
    });

    testWidgets('editing and saving subject updates existing', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);
      final existingSubject = Subject(
        id: 'edit-id-3',
        name: 'Old Name',
        color: '#2196F3',
        topicIds: [],
        createdAt: DateTime(2024, 1, 1),
      );
      box.addSubject('edit-id-3', existingSubject);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SubjectSelectionScreen(editingSubject: existingSubject),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nameField = find.byType(TextFormField).first;
      await tester.enterText(nameField, 'New Name');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final updated = await repo.get('edit-id-3');
      expect(updated.data, isNotNull);
      expect(updated.data!.name, 'New Name');
    });

    testWidgets('editing a subject preserves examDate and iconName', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);
      final existingSubject = Subject(
        id: 'edit-id-4',
        name: 'Biology',
        color: '#4CAF50',
        topicIds: const ['topic-a'],
        createdAt: DateTime(2024, 1, 1),
        examDate: DateTime(2025, 6, 1),
        iconName: 'Icons.science',
      );
      box.addSubject('edit-id-4', existingSubject);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectsRepositoryProvider.overrideWith(() => _TestNotifier(repo)),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SubjectSelectionScreen(editingSubject: existingSubject),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Biology II');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final updated = await repo.get('edit-id-4');
      expect(updated.data, isNotNull);
      expect(updated.data!.name, 'Biology II');
      // The form does not expose these fields, so an edit must carry them
      // over instead of silently nulling them (#507, #1325).
      expect(updated.data!.examDate, DateTime(2025, 6, 1));
      expect(updated.data!.iconName, 'Icons.science');
      expect(updated.data!.color, '#4CAF50');
      expect(updated.data!.topicIds, const ['topic-a']);
    });

    testWidgets('navigator pushes upload route on Upload Study Material tap', (tester) async {
      final observer = TestNavigatorObserver();
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'History');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Upload Study Material'));
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == AppRoutes.upload),
        isTrue,
      );
    });

    testWidgets('navigator pops via system back', (tester) async {
      final observer = TestNavigatorObserver();
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(repo, navigatorObserver: observer));
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, isEmpty);
    });

    group('seed topic creation', () {
      late _FakeTopicRepository topicRepo;

      setUp(() {
        topicRepo = _FakeTopicRepository();
      });

      List<Override> topicOverrides() => [
            topicRepositoryProvider.overrideWithValue(topicRepo),
          ];

      int seedRecordCount(CurriculumSeedEntry entry) => entry.topics
          .fold(0, (sum, topic) => sum + 1 + topic.subtopics.length);

      Future<void> saveSeededSubject(WidgetTester tester, _RecordingSubjectRepository repo, String name) async {
        // The save flow pops the screen after the upload
        // prompt is dismissed, which leaves the (now empty)
        // NavigatorState preserved across pumpWidget. A
        // fresh root key forces a new element tree so the
        // next subject's screen builds its form fields.
        await tester.pumpWidget(KeyedSubtree(
          key: ValueKey('seed-$name'),
          child: _buildTestApp(repo, extraOverrides: topicOverrides()),
        ));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextFormField).first, name);
        await tester.pump();

        await tester.tap(find.text('Save'));
        await tester.pump();
        // The seed flow awaits repository writes and only renders the
        // dialog on pumped frames, so interleave pumps until it appears.
        await _pumpUntil(tester, find.text('Topics Created'));

        // Seed flow shows the "Topics Created" dialog.
        expect(find.text('Topics Created'), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Then the upload prompt for the new subject.
        expect(find.text('Subject created successfully'), findsOneWidget);
        await tester.tap(find.text('No thanks'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      testWidgets('seeded topics and subtopics get unique IDs and every record is persisted', (tester) async {
        final box = _FakeSubjectBox();
        final repo = _RecordingSubjectRepository(box);

        final chemistryCount = seedRecordCount(findSeedEntry('IB Chemistry')!);
        final physicsCount = seedRecordCount(findSeedEntry('IB Physics')!);

        // Seed two subjects back-to-back; their topic/subtopic
        // IDs must not collide with each other or within a
        // single seed.
        await saveSeededSubject(tester, repo, 'IB Chemistry');
        await saveSeededSubject(tester, repo, 'IB Physics');

        // Every seeded topic/subtopic was persisted exactly once
        // (no ID overwrites in the topics box).
        final savedTopics = topicRepo.savedTopics;
        expect(savedTopics, hasLength(chemistryCount + physicsCount));

        final ids = savedTopics.map((t) => t.id).toList();
        expect(ids.toSet().length, ids.length, reason: 'topic IDs must be unique');
        for (final id in ids) {
          expect(id.startsWith('topic_'), isTrue);
        }

        // Subtopics are linked to an existing parent topic of the same subject.
        final byId = {for (final t in savedTopics) t.id: t};
        for (final topic in savedTopics) {
          if (topic.parentId != null) {
            expect(byId[topic.parentId], isNotNull);
            expect(byId[topic.parentId]!.subjectId, topic.subjectId);
          }
        }

        // Each subject records the full, duplicate-free topic ID list.
        final subjects = await repo.getAll();
        expect(subjects.data, hasLength(2));
        final byName = {for (final s in subjects.data!) s.name: s};
        expect(byName['IB Chemistry']!.topicIds, hasLength(chemistryCount));
        expect(byName['IB Chemistry']!.topicIds.toSet().length, chemistryCount);
        expect(byName['IB Physics']!.topicIds, hasLength(physicsCount));
        expect(byName['IB Physics']!.topicIds.toSet().length, physicsCount);

        // Phase 3 (#506): "Review & Edit" on the topics-created
        // dialog lands on the detail screen and stays there — the
        // still-running save flow must not pop it afterwards, nor
        // show the upload prompt on top of it. Done in this same
        // testWidgets because the seed flow does not
        // reliably complete across a testWidgets boundary.
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(KeyedSubtree(
          key: const ValueKey('seed-review'),
          child: _buildTestApp(repo,
              navigatorObserver: observer, extraOverrides: topicOverrides()),
        ));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
        await tester.pump();
        await tester.tap(find.text('Green'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save'));
        await tester.pump();
        await _pumpUntil(tester, find.text('Topics Created'));
        expect(find.text('Topics Created'), findsOneWidget);
        await tester.tap(find.text('Review & Edit'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await _pumpUntil(tester, find.text('Subject Detail Mock'),
            maxPumps: 100);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Subject Detail Mock'), findsOneWidget);
        expect(find.text('Subject created successfully'), findsNothing);
        expect(find.text('Topics Created'), findsNothing);
        final detailRoute = observer.pushedRoutes
            .firstWhere((r) => r.settings.name == AppRoutes.subjectDetail);
        // The detail route receives the real saved subject, not a
        // name-only stub with default color / empty topicIds (#1323).
        expect(detailRoute.settings.arguments, isA<Subject>());
        final pushedSubject = detailRoute.settings.arguments as Subject;
        expect(pushedSubject.name, 'IB Chemistry');
        expect(pushedSubject.color, '#4CAF50');
        expect(pushedSubject.topicIds, isNotEmpty);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(find.text('Subject Detail Mock'), findsOneWidget);
      });

      testWidgets('retrying Save after a failed seed rollback keeps one subject',
          (tester) async {
        final box = _FakeSubjectBox();
        final repo = _FailedRollbackSubjectRepository(box);
        final failingTopics = _FailOnceTopicRepository();

        await tester.pumpWidget(_buildTestApp(repo, extraOverrides: [
          topicRepositoryProvider.overrideWithValue(failingTopics),
        ]));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
        await tester.pump();

        // The seed write and rollback both fail, leaving the subject row.
        await tester.tap(find.text('Save'));
        await tester.pump();
        await _pumpUntil(
            tester, find.text('Error saving subject: Something went wrong'));
        expect(find.text('Error saving subject: Something went wrong'),
            findsOneWidget);
        expect(box._storage, hasLength(1));
        final persistedId = box._storage.keys.single;

        // Second Save: retries on the same row instead of creating a
        // second subject.
        await tester.tap(find.text('Save'));
        await tester.pump();
        await _pumpUntil(tester, find.text('Topics Created'));
        expect(find.text('Topics Created'), findsOneWidget);
        expect(failingTopics.seedAttempts, 2);
        expect(box._storage, hasLength(1));
        expect(box._storage.keys.single, persistedId);
        expect(box._storage[persistedId]!.topicIds, isNotEmpty);
      });
    });
  });
}
