import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/mentor/presentation/widgets/reported_feedback_panel.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class FakeLessonFeedbackRepository extends LessonFeedbackRepository {
  final List<LessonFeedbackModel> _store;

  FakeLessonFeedbackRepository(this._store);

  @override
  bool get isOpen => true;

  @override
  Future<Result<void>> openBox(String boxName) async => Result.success(null);

  @override
  Future<Result<List<LessonFeedbackModel>>> getReported() async {
    return Result.success(
        _store.where((f) => f.reportedIncorrect).toList());
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getReportedByStudent(
      String studentId) async {
    return Result.success(_store
        .where((f) => f.reportedIncorrect && f.studentId == studentId)
        .toList());
  }
}

class FailingLessonFeedbackRepository extends LessonFeedbackRepository {
  @override
  Future<Result<List<LessonFeedbackModel>>> getReported() async {
    return Result.failure('reported read failed');
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getReportedByStudent(
      String studentId) async {
    return Result.failure('reported read failed');
  }
}

LessonFeedbackModel makeReported({
  String id = 'r1',
  String targetType = 'explanation',
  String sentiment = 'negative',
  int starRating = 2,
  String? comment,
  String? lessonId,
  String? messageId,
}) {
  return LessonFeedbackModel(
    id: id,
    studentId: 's1',
    targetType: targetType,
    lessonId: lessonId,
    messageId: messageId,
    sentiment: sentiment,
    starRating: starRating,
    comment: comment,
    reportedIncorrect: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows empty state when no reported feedback', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lessonFeedbackRepositoryProvider
              .overrideWithValue(FakeLessonFeedbackRepository([])),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReportedFeedbackPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No reported content yet.'), findsOneWidget);
  });

  testWidgets('surfaces reported feedback with target and comment',
      (tester) async {
    final item = makeReported(
      targetType: 'lesson',
      comment: 'The formula was wrong',
      lessonId: 'L-42',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lessonFeedbackRepositoryProvider
              .overrideWithValue(FakeLessonFeedbackRepository([item])),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReportedFeedbackPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reported AI content'), findsOneWidget);
    expect(find.text('Lesson'), findsOneWidget);
    expect(find.text('The formula was wrong'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(2));
  });

  testWidgets('never shows or reads out an internal id (#4112)',
      (tester) async {
    const lessonId = '3f2a77aa-0d51-4c0e-9a10-1f0b6c1d2e3f';
    const messageId = '9c1b22bb-7e42-4a7d-8b21-5a4c3d2e1f00';
    final semantics = tester.ensureSemantics();
    final items = [
      makeReported(
          id: 'a', targetType: 'lesson', comment: 'Wrong sum', lessonId: lessonId),
      makeReported(id: 'b', comment: 'Unclear', messageId: messageId),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lessonFeedbackRepositoryProvider
              .overrideWithValue(FakeLessonFeedbackRepository(items)),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReportedFeedbackPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final id in [lessonId, messageId]) {
      expect(find.textContaining(id), findsNothing);
      expect(find.bySemanticsLabel(RegExp(id)), findsNothing);
    }
    expect(find.text('Lesson'), findsOneWidget);
    expect(find.text('Explanation'), findsOneWidget);
    expect(find.text('Wrong sum'), findsOneWidget);
    expect(find.text('Unclear'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    semantics.dispose();
  });

  testWidgets('colours each sentiment by its meaning (#2060)', (tester) async {
    // Positive and neutral entries used to render in the error colour.
    final items = [
      makeReported(id: 'pos', sentiment: 'positive'),
      makeReported(id: 'neg', sentiment: 'negative'),
      makeReported(id: 'neutral', sentiment: 'none'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lessonFeedbackRepositoryProvider
              .overrideWithValue(FakeLessonFeedbackRepository(items)),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReportedFeedbackPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final colorScheme = Theme.of(
      tester.element(find.byType(ReportedFeedbackPanel)),
    ).colorScheme;
    expect(
      tester.widget<Icon>(find.byIcon(Icons.thumb_up_outlined)).color,
      colorScheme.primary,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.thumb_down_outlined)).color,
      colorScheme.error,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.remove_outlined)).color,
      colorScheme.onSurfaceVariant,
    );
  });

  testWidgets('star rating is announced once with its value (#3873)',
      (tester) async {
    final handle = tester.ensureSemantics();
    final item = makeReported(starRating: 3);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lessonFeedbackRepositoryProvider
              .overrideWithValue(FakeLessonFeedbackRepository([item])),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReportedFeedbackPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // One node carries the whole rating - the icons add nothing on their own.
    expect(find.bySemanticsLabel('3 out of 5 stars'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'out of 5 stars')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('chip and stars fit at 2.0x text scale without overflow (#3873)',
      (tester) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final item = makeReported(
      targetType: 'explanation',
      starRating: 5,
      comment: 'A long enough comment to keep the tile realistic',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lessonFeedbackRepositoryProvider
              .overrideWithValue(FakeLessonFeedbackRepository([item])),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: const Scaffold(body: ReportedFeedbackPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(5));
  });

  testWidgets('shows the error state, not the empty state, when the read fails',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lessonFeedbackRepositoryProvider
              .overrideWithValue(FailingLessonFeedbackRepository()),
          studentIdValueProvider.overrideWithValue('s1'),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ReportedFeedbackPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('An error occurred. Please try again.'), findsOneWidget);
    expect(find.text('No reported content yet.'), findsNothing);
  });
}
