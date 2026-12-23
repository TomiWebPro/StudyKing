import 'package:flutter/material.dart';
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
  Future<void> openBox(String boxName) async {}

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
    expect(find.text('Lesson: L-42'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(2));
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
