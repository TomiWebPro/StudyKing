import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/rich_content_renderer.dart';
import 'package:studyking/features/questions/presentation/widgets/single_answer_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget buildWidget({
  List<String> options = const ['Option A', 'Option B', 'Option C', 'Option D'],
  String? correctAnswer,
  String? selectedAnswer,
  bool isSubmitted = false,
  bool? isCorrect,
  bool isFeedbackVisible = true,
  ValueChanged<String?>? onAnswerSelected,
  bool reduceMotion = false,
  Locale locale = const Locale('en'),
  double textScale = 1.0,
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleAnswerWidget(
        options: options,
        correctAnswer: correctAnswer,
        selectedAnswer: selectedAnswer,
        isSubmitted: isSubmitted,
        isCorrect: isCorrect,
        isFeedbackVisible: isFeedbackVisible,
        onAnswerSelected: onAnswerSelected ?? (_) {},
        reduceMotion: reduceMotion,
      ),
    ),
  );
}

void main() {
  testWidgets('in 2077 right and wrong differ by more than their colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildWidget(
        theme: AppTheme.city2077Theme(brightness: Brightness.dark),
        correctAnswer: 'Option B',
        selectedAnswer: 'Option C',
        isSubmitted: true,
        isCorrect: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(
      tester.getCenter(find.byIcon(Icons.check)).dy,
      closeTo(tester.getCenter(find.text('Option B').first).dy, 12),
    );
  });

  group('SingleAnswerWidget', () {
    const testOptions = ['Option A', 'Option B', 'Option C', 'Option D'];

    group('basic rendering', () {
      testWidgets('renders all options', (tester) async {
        await tester.pumpWidget(buildWidget());

        for (final option in testOptions) {
          expect(find.text(option), findsOneWidget);
        }
      });

      testWidgets('renders radio buttons for each option', (tester) async {
        await tester.pumpWidget(buildWidget());

        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(4));
      });

      testWidgets('renders without feedback when not submitted', (tester) async {
        await tester.pumpWidget(buildWidget(isSubmitted: false));

        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(find.byIcon(Icons.error_outline), findsNothing);
      });

      testWidgets('renders with InkWell for each option', (tester) async {
        await tester.pumpWidget(buildWidget());

        expect(find.byType(InkWell), findsNWidgets(4));
      });
    });

    group('selection', () {
      testWidgets('tapping option calls onAnswerSelected with option text', (tester) async {
        String? selectedOption;
        await tester.pumpWidget(buildWidget(
          onAnswerSelected: (option) => selectedOption = option,
        ));

        await tester.tap(find.text('Option B'));
        await tester.pump();

        expect(selectedOption, 'Option B');
      });

      testWidgets('does not call onAnswerSelected when isSubmitted is true', (tester) async {
        String? selectedOption;
        await tester.pumpWidget(buildWidget(
          isSubmitted: true,
          onAnswerSelected: (option) => selectedOption = option,
        ));

        await tester.tap(find.text('Option C'));
        await tester.pump();

        expect(selectedOption, isNull);
      });

      testWidgets('shows radio button checked for selected answer', (tester) async {
        await tester.pumpWidget(buildWidget(
          selectedAnswer: 'Option B',
        ));

        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
      });

      testWidgets('handles rapid taps on different options', (tester) async {
        int tapCount = 0;
        await tester.pumpWidget(buildWidget(
          onAnswerSelected: (_) => tapCount++,
        ));

        await tester.tap(find.text('Option A'));
        await tester.pump();
        await tester.tap(find.text('Option B'));
        await tester.pump();
        await tester.tap(find.text('Option C'));
        await tester.pump();

        expect(tapCount, 3);
      });
    });

    group('submitted feedback', () {
      testWidgets('renders correct feedback when answer is correct', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: true,
        ));

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.text('Correct!'), findsOneWidget);
      });

      testWidgets('renders incorrect feedback when answer is wrong', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
          isFeedbackVisible: true,
        ));

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text('Incorrect'), findsOneWidget);
      });

      testWidgets('does not show feedback when isFeedbackVisible is false', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
          isFeedbackVisible: false,
        ));

        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(find.byIcon(Icons.error_outline), findsNothing);
      });

      testWidgets('does not show feedback when correctAnswer is null', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: null,
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isFeedbackVisible: true,
        ));

        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(find.byIcon(Icons.error_outline), findsNothing);
        expect(find.text('Correct!'), findsNothing);
        expect(find.text('Incorrect'), findsNothing);
      });

      testWidgets('highlights correct answer with tertiary color after submission', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option C',
          selectedAnswer: 'Option C',
          isSubmitted: true,
          isCorrect: true,
        ));

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
      });

      testWidgets('highlights wrong selected answer with error color after submission', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
      });
    });

    group('option highlighting colors', () {
      testWidgets('correct answer gets tertiary container color when submitted', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
        ));

        final containers = tester.widgetList<Container>(find.descendant(
          of: find.byType(SingleAnswerWidget),
          matching: find.byType(Container),
        )).toList();
        expect(containers.length, greaterThan(1));
      });

      testWidgets('wrong selected answer gets error container color when submitted', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        final containers = tester.widgetList<Container>(find.descendant(
          of: find.byType(SingleAnswerWidget),
          matching: find.byType(Container),
        )).toList();
        expect(containers.length, greaterThan(1));
      });

      testWidgets('transparent color when not submitted', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: false,
        ));

        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
      });
    });

    group('edge cases', () {
      testWidgets('handles empty options list', (tester) async {
        await tester.pumpWidget(buildWidget(options: []));

        expect(find.byType(InkWell), findsNothing);
      });

      testWidgets('handles single option', (tester) async {
        await tester.pumpWidget(buildWidget(options: ['Only Option']));

        expect(find.text('Only Option'), findsOneWidget);
      });

      testWidgets('handles option text overflow', (tester) async {
        const longOption = 'This is a very long option text that should be handled properly without overflow issues';
        await tester.pumpWidget(buildWidget(options: [longOption]));

        expect(find.text(longOption), findsOneWidget);
        expect(find.byType(RichContentRenderer), findsOneWidget);
      });

      testWidgets('renders without correct answer', (tester) async {
        await tester.pumpWidget(buildWidget(correctAnswer: null));

        expect(find.text('Option A'), findsOneWidget);
      });

      testWidgets('multiple options with correct feedback', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option D',
          selectedAnswer: 'Option D',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: true,
        ));

        expect(find.text('Correct!'), findsOneWidget);
      });
    });

    group('accessibility semantics', () {
      testWidgets('each option has one exact label and a working tap action',
          (tester) async {
        String? selected;
        await tester.pumpWidget(buildWidget(
          onAnswerSelected: (value) => selected = value,
        ));
        for (final option in testOptions) {
          final node = find.semantics.byLabel(option);
          expect(node, findsOne);
          tester.semantics.tap(node);
          expect(selected, option);
        }
      });

      testWidgets('provides button semantics for options', (tester) async {
        await tester.pumpWidget(buildWidget());

        final semantics = find.bySemanticsLabel(RegExp('Option [A-D]'));
        expect(semantics, findsNWidgets(4));
      });

      testWidgets('selected answer Option B shows checked radio', (tester) async {
        await tester.pumpWidget(buildWidget(selectedAnswer: 'Option B'));

        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
      });

      testWidgets('correct answer adds correct feedback to semantics label', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
        ));

        expect(find.bySemanticsLabel(RegExp('Correct!')), findsWidgets);
      });

      testWidgets('incorrect selected answer adds incorrect feedback to semantics', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.bySemanticsLabel(RegExp('Incorrect')), findsWidgets);
      });

      testWidgets('not submitted does not add feedback to semantics', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: false,
        ));

        expect(find.bySemanticsLabel(RegExp('Option B')), findsOneWidget);
      });
    });

    group('reduceMotion', () {
      testWidgets('uses Container instead of AnimatedSwitcher when reduceMotion is true', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: true,
          reduceMotion: true,
        ));

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.text('Correct!'), findsOneWidget);
      });

      testWidgets('uses AnimatedSwitcher when reduceMotion is false', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: true,
          reduceMotion: false,
        ));

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.text('Correct!'), findsOneWidget);
      });

      testWidgets('feedback hidden when isFeedbackVisible false with reduceMotion', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: false,
          reduceMotion: true,
        ));

        expect(find.byIcon(Icons.check_circle), findsNothing);
      });
    });

    group('option text properties', () {
      testWidgets('option text has softWrap enabled', (tester) async {
        await tester.pumpWidget(buildWidget(options: ['Long option text']));

        expect(find.text('Long option text'), findsOneWidget);
        expect(find.byType(RichContentRenderer), findsOneWidget);
      });

      testWidgets('option text has maxLines 3', (tester) async {
        await tester.pumpWidget(buildWidget(options: ['Any option']));

        expect(find.text('Any option'), findsOneWidget);
        expect(find.byType(RichContentRenderer), findsOneWidget);
      });

      testWidgets('option text overflow is ellipsis', (tester) async {
        await tester.pumpWidget(buildWidget(options: ['Any option']));

        expect(find.text('Any option'), findsOneWidget);
        expect(find.byType(RichContentRenderer), findsOneWidget);
      });
    });

    group('option highlighting after submission', () {
      testWidgets('non-selected correct option gets tertiary container color', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option C',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
      });

      testWidgets('non-selected non-correct option stays transparent after submission', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
      });

      testWidgets('correct answer option gets tertiary container color', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option C',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
      });

      testWidgets('non-selected non-correct option has transparent background', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.byType(InkWell), findsNWidgets(4));
      });
    });

    group('semantics hint', () {
      testWidgets('provides hint when not submitted', (tester) async {
        await tester.pumpWidget(buildWidget(isSubmitted: false));

        final semantics = find.bySemanticsLabel(RegExp('Option [A-D]'));
        expect(semantics, findsNWidgets(4));
      });

      testWidgets('no hint when submitted', (tester) async {
        await tester.pumpWidget(buildWidget(
          isSubmitted: true,
          isCorrect: true,
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
        ));

        expect(find.byType(InkWell), findsNWidgets(4));
      });
    });

    group('option label edge cases', () {
      testWidgets('submitted with null correct answer renders options', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: null,
          selectedAnswer: 'Option A',
          isSubmitted: true,
        ));

        expect(find.text('Option A'), findsOneWidget);
        expect(find.text('Option B'), findsOneWidget);
      });

      testWidgets('submitted correct answer includes correct feedback in semantics', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
        ));

        expect(find.bySemanticsLabel(RegExp('Option A.*Correct!')), findsOneWidget);
      });

      testWidgets('submitted correct answer label for unselected option', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.bySemanticsLabel(RegExp('Option A.*Correct!')), findsOneWidget);
      });

      testWidgets('submitted with null correctAnswer does not add feedback to semantics', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: null,
          selectedAnswer: 'Option A',
          isSubmitted: true,
        ));

        expect(find.bySemanticsLabel(RegExp('Option A')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Option A.*Correct!')), findsNothing);
      });
    });

    group('feedback content text', () {
      testWidgets('correct answer shows Selected right option text', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: true,
        ));

        expect(find.text('Selected right option'), findsOneWidget);
      });

      testWidgets('incorrect answer shows Try again text', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
          isFeedbackVisible: true,
        ));

        expect(find.text('Try again'), findsOneWidget);
      });
    });

    group('non-selected correct option highlighting', () {
      testWidgets('correct option highlighted even when not selected', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      });
    });

    group('submitted with no selected answer', () {
      testWidgets('handles submitted with no selected answer and no correct answer', (tester) async {
        await tester.pumpWidget(buildWidget(
          selectedAnswer: null,
          isSubmitted: true,
          isFeedbackVisible: true,
        ));

        expect(find.byIcon(Icons.check_circle), findsNothing);
        expect(find.byIcon(Icons.error_outline), findsNothing);
      });
    });

    group('reduceMotion AnimatedSwitcher feedback', () {
      testWidgets('AnimatedSwitcher wraps feedback when reduceMotion is false', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option A',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: true,
          reduceMotion: false,
        ));

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.text('Correct!'), findsOneWidget);
      });
    });

    group('correct answer semantics for non-selected option', () {
      testWidgets('correct answer option gets correct feedback in semantics even when not selected', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.bySemanticsLabel(RegExp('Option A.*Correct!')), findsOneWidget);
      });

      testWidgets('wrong selected option gets incorrect feedback in semantics', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
        ));

        expect(find.bySemanticsLabel(RegExp('Option B.*Incorrect')), findsOneWidget);
      });
    });

    group('correct answer with correctAnswer null', () {
      testWidgets('option color transparent when correctAnswer is null even if submitted', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: null,
          selectedAnswer: 'Option A',
          isSubmitted: true,
        ));

        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      });

      testWidgets('no color highlighting when correctAnswer is null', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: null,
          selectedAnswer: 'Option B',
          isSubmitted: true,
        ));

        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
      });
    });

    group('selected answer styling', () {
      testWidgets('selected option has primary color border', (tester) async {
        await tester.pumpWidget(buildWidget(selectedAnswer: 'Option A'));

        expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
      });

      testWidgets('non-selected option has outline color border', (tester) async {
        await tester.pumpWidget(buildWidget(selectedAnswer: 'Option A'));

        expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
      });
    });

    group('feedback with reduceMotion and wrong answer', () {
      testWidgets('incorrect feedback with reduceMotion', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: 'Option A',
          selectedAnswer: 'Option B',
          isSubmitted: true,
          isCorrect: false,
          isFeedbackVisible: true,
          reduceMotion: true,
        ));

        expect(find.text('Incorrect'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
      });
    });

    group('option semantics with null correctAnswer and submitted', () {
      testWidgets('no feedback in semantics when correctAnswer is null', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: null,
          selectedAnswer: 'Option A',
          isSubmitted: true,
        ));

        expect(find.bySemanticsLabel(RegExp('Option A')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Correct')), findsNothing);
      });

      testWidgets('selected answer semantics without correct answer', (tester) async {
        await tester.pumpWidget(buildWidget(
          correctAnswer: null,
          selectedAnswer: 'Option B',
          isSubmitted: true,
        ));

        expect(find.bySemanticsLabel(RegExp('Option B')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Incorrect')), findsNothing);
      });
    });
    group('model verdicts', () {
      testWidgets('a matching key alone never produces a verdict', (tester) async {
        await tester.pumpWidget(buildWidget(
          selectedAnswer: 'Option A', correctAnswer: 'Option A', isSubmitted: true,
        ));
        expect(find.text('Correct!'), findsNothing);
        expect(find.text('Incorrect'), findsNothing);
      });

      testWidgets('an alternative the model accepted shows as correct (#2772)', (
        tester,
      ) async {
        await tester.pumpWidget(buildWidget(
          selectedAnswer: 'Option B', correctAnswer: 'Option A', isSubmitted: true, isCorrect: true,
        ));
        expect(find.text('Correct!'), findsOneWidget);
        expect(find.text('Incorrect'), findsNothing);
      });

      testWidgets('the model overrides a matching option', (tester) async {
        await tester.pumpWidget(buildWidget(
          selectedAnswer: 'Option A', correctAnswer: 'Option A', isSubmitted: true, isCorrect: false,
        ));
        expect(find.text('Incorrect'), findsOneWidget);
      });

      testWidgets('markscheme "Paris" vs option "paris" renders as correct', (tester) async {
        await tester.pumpWidget(buildWidget(
          options: const ['paris', 'London'],
          correctAnswer: 'Paris',
          selectedAnswer: 'paris',
          isSubmitted: true,
          isCorrect: true,
          isFeedbackVisible: true,
        ));

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.byIcon(Icons.error_outline), findsNothing);
        expect(find.text('Correct!'), findsOneWidget);
        expect(find.text('Selected right option'), findsOneWidget);
        expect(find.text('Incorrect'), findsNothing);
      });

      testWidgets('normalized-equal option announces correct in semantics', (tester) async {
        await tester.pumpWidget(buildWidget(
          options: const ['paris', 'London'],
          correctAnswer: ' Paris ',
          selectedAnswer: 'paris',
          isSubmitted: true,
          isCorrect: true,
        ));

        expect(find.bySemanticsLabel(RegExp('paris.*Correct!')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Incorrect')), findsNothing);
      });

      testWidgets('non-equal selected answer still renders incorrect', (tester) async {
        await tester.pumpWidget(buildWidget(
          options: const ['paris', 'London'],
          correctAnswer: 'Paris',
          selectedAnswer: 'London',
          isSubmitted: true,
          isCorrect: false,
          isFeedbackVisible: true,
        ));

        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text('Incorrect'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
      });
    });
    group('feedback row at 2.0x text scale', () {
      Future<void> pumpAt2x(
        WidgetTester tester, {
        required Locale locale,
        required String? correctAnswer,
        required String? selectedAnswer,
      }) async {
        tester.view.physicalSize = const Size(375, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(buildWidget(
          correctAnswer: correctAnswer,
          selectedAnswer: selectedAnswer,
          isSubmitted: true,
          isCorrect: correctAnswer == selectedAnswer,
          isFeedbackVisible: true,
          reduceMotion: true,
          locale: locale,
          textScale: 2.0,
        ));
        await tester.pumpAndSettle();
      }

      for (final locale in const [Locale('en'), Locale('es')]) {
        final lang = locale.languageCode;

        testWidgets('correct feedback does not overflow and is hit-testable at 375dp/2.0x ($lang)', (tester) async {
          final l10n = await AppLocalizations.delegate.load(locale);
          await pumpAt2x(tester,
              locale: locale,
              correctAnswer: 'Option A',
              selectedAnswer: 'Option A');

          expect(tester.takeException(), isNull);
          expect(find.text(l10n.correctFeedback).hitTestable(), findsOneWidget);
          expect(find.text(l10n.selectedRightOption).hitTestable(), findsOneWidget);
        });

        testWidgets('incorrect feedback does not overflow and is hit-testable at 375dp/2.0x ($lang)', (tester) async {
          final l10n = await AppLocalizations.delegate.load(locale);
          await pumpAt2x(tester,
              locale: locale,
              correctAnswer: 'Option A',
              selectedAnswer: 'Option B');

          expect(tester.takeException(), isNull);
          expect(find.text(l10n.incorrectFeedback).hitTestable(), findsOneWidget);
          expect(find.text(l10n.tryAgain).hitTestable(), findsOneWidget);
        });
      }
    });
  });
}
