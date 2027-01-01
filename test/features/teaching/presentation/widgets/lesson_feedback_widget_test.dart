import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';
import 'package:studyking/features/teaching/presentation/widgets/lesson_feedback_widget.dart';
import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakeRepo extends LessonFeedbackRepository {
  final List<LessonFeedbackModel> stored = [];
  bool open = true;

  @override
  bool get isOpen => open;

  @override
  Future<Result<String>> submitFeedback({
    required String studentId,
    required String targetType,
    String? lessonId,
    String? messageId,
    String sentiment = 'none',
    int starRating = 0,
    String? comment,
    bool reportedIncorrect = false,
  }) async {
    if (!open) return Result.failure('closed');
    final model = LessonFeedbackModel(
      id: 'gen-${stored.length}',
      studentId: studentId,
      targetType: targetType,
      lessonId: lessonId,
      messageId: messageId,
      sentiment: sentiment,
      starRating: starRating,
      comment: comment,
      reportedIncorrect: reportedIncorrect,
    );
    stored.add(model);
    return Result.success(model.id);
  }
}

Widget buildFeedbackTest(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('LessonFeedbackWidget', () {
    testWidgets('renders feedback controls and submits feedback',
        (tester) async {
      final fake = _FakeRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          ],
          child: buildFeedbackTest(
            const LessonFeedbackWidget(
              studentId: 'test-student',
              targetType: 'explanation',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
          tester.element(find.byType(LessonFeedbackWidget)))!;
      expect(find.text(l10n.feedbackSectionTitle), findsOneWidget);
      expect(find.text(l10n.feedbackThumbsUp), findsOneWidget);
      expect(find.text(l10n.feedbackThumbsDown), findsOneWidget);

      await tester.tap(find.text(l10n.feedbackThumbsUp));
      await tester.pumpAndSettle();

      final stars = find.byIcon(Icons.star_outline_rounded);
      expect(stars, findsNWidgets(5));
      for (var index = 0; index < 5; index++) {
        final button = find.ancestor(of: stars.at(index), matching: find.byType(IconButton));
        expect(tester.widget<IconButton>(button).tooltip, l10n.feedbackStars(index + 1));
        expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
      }
      await tester.tap(stars.at(3));
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.feedbackSubmit));
      await tester.pumpAndSettle();

      expect(fake.stored, hasLength(1));
      expect(fake.stored.first.studentId, 'test-student');
      expect(fake.stored.first.sentimentEnum.name, 'positive');
      expect(fake.stored.first.starRating, 4);
      expect(find.text(l10n.feedbackThanks), findsOneWidget);
    });

    testWidgets('reporting incorrect content sets the flag', (tester) async {
      final fake = _FakeRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          ],
          child: buildFeedbackTest(
            const LessonFeedbackWidget(
              studentId: 'test-student',
              targetType: 'content',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
          tester.element(find.byType(LessonFeedbackWidget)))!;
      await tester.tap(find.text(l10n.feedbackReportIncorrect));
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.feedbackSubmit));
      await tester.pumpAndSettle();

      expect(fake.stored, hasLength(1));
      expect(fake.stored.first.reportedIncorrect, isTrue);
      expect(find.text(l10n.feedbackReportedBadge), findsOneWidget);
    });

    testWidgets('shows an error message when submission fails',
        (tester) async {
      final fake = _FakeRepo()..open = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          ],
          child: buildFeedbackTest(
            const LessonFeedbackWidget(
              studentId: 'test-student',
              targetType: 'explanation',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
          tester.element(find.byType(LessonFeedbackWidget)))!;
      // Submit is disabled until there is input, so give it one before
      // exercising the repository failure path.
      await tester.tap(find.text(l10n.feedbackThumbsUp));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.feedbackSubmit));
      await tester.pumpAndSettle();

      expect(fake.stored, isEmpty);
      expect(find.text(l10n.somethingWentWrong), findsOneWidget);
      expect(find.text(l10n.feedbackThanks), findsNothing);
      expect(
          find.text(l10n.feedbackSectionTitle), findsOneWidget);
    });

    testWidgets('submit with no input stores nothing and shows no thanks view',
        (tester) async {
      final fake = _FakeRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          ],
          child: buildFeedbackTest(
            const LessonFeedbackWidget(
              studentId: 'test-student',
              targetType: 'explanation',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
          tester.element(find.byType(LessonFeedbackWidget)))!;
      final submitButton = tester.widget<FilledButton>(
        find.byWidgetPredicate((w) => w is FilledButton),
      );
      expect(submitButton.onPressed, isNull);

      await tester.tap(find.text(l10n.feedbackSubmit));
      await tester.pumpAndSettle();

      expect(fake.stored, isEmpty);
      expect(find.text(l10n.feedbackThanks), findsNothing);
      expect(find.text(l10n.feedbackSectionTitle), findsOneWidget);
    });

    testWidgets('a comment alone is enough to submit one row', (tester) async {
      final fake = _FakeRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          ],
          child: buildFeedbackTest(
            const LessonFeedbackWidget(
              studentId: 'test-student',
              targetType: 'explanation',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
          tester.element(find.byType(LessonFeedbackWidget)))!;
      await tester.enterText(find.byType(TextField), 'Only a comment');
      await tester.pumpAndSettle();

      final submitButton = tester.widget<FilledButton>(
        find.byWidgetPredicate((w) => w is FilledButton),
      );
      expect(submitButton.onPressed, isNotNull);

      await tester.tap(find.text(l10n.feedbackSubmit));
      await tester.pumpAndSettle();

      expect(fake.stored, hasLength(1));
      expect(fake.stored.first.comment, 'Only a comment');
      expect(fake.stored.first.sentimentEnum.name, 'none');
      expect(fake.stored.first.starRating, 0);
      expect(find.text(l10n.feedbackThanks), findsOneWidget);
    });

    testWidgets('optional comment is persisted when provided',
        (tester) async {
      final fake = _FakeRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          ],
          child: buildFeedbackTest(
            const LessonFeedbackWidget(
              studentId: 'test-student',
              targetType: 'lesson',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
          tester.element(find.byType(LessonFeedbackWidget)))!;
      await tester.enterText(
        find.byType(TextField), 'Please slow down next time');
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.feedbackSubmit));
      await tester.pumpAndSettle();

      expect(fake.stored, hasLength(1));
      expect(fake.stored.first.comment, 'Please slow down next time');
    });

    testWidgets('exposes rating and sentiment state to semantics (#4012)',
        (tester) async {
      final handle = tester.ensureSemantics();
      final fake = _FakeRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(fake),
          ],
          child: buildFeedbackTest(
            const LessonFeedbackWidget(
              studentId: 'test-student',
              targetType: 'explanation',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
          tester.element(find.byType(LessonFeedbackWidget)))!;

      // The thumbs control exposes its toggled state, not only its colour.
      await tester.tap(find.text(l10n.feedbackThumbsUp));
      await tester.pumpAndSettle();
      final thumbNode = tester.getSemantics(find.text(l10n.feedbackThumbsUp));
      expect(
        thumbNode.getSemanticsData().flagsCollection.isToggled.toBoolOrNull(),
        isTrue,
        reason: 'thumbs-up must announce isToggled when selected',
      );

      // The tapped star exposes the rating value.
      await tester.tap(find.byTooltip(l10n.feedbackStars(3)));
      await tester.pumpAndSettle();
      final starNode =
          tester.getSemantics(find.byTooltip(l10n.feedbackStars(3)));
      expect(
        starNode.getSemanticsData().value,
        contains('3'),
        reason: 'the star node must carry the rating value',
      );
      handle.dispose();
    });
  });
}
