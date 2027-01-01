import 'dart:ui' show Tristate;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/llm_providers.dart' show llmAnswerEvaluatorProvider;
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/teaching/presentation/widgets/slides_presentation_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';
import '../../../../helpers/model_grader.dart';

Widget buildApp(Widget widget, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: ProviderScope(
      overrides: [
        llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
      ],
      child: Scaffold(body: widget),
    ),
  );
}

LessonBlock slideBlock({String content = 'Slide content', SlideType? slideType}) {
  return LessonBlock(
    id: 'block-1',
    subjectId: 'subj-1',
    lessonId: 'lesson-1',
    type: LessonBlockType.slide,
    content: content,
    slideType: slideType,
  );
}

void main() {
  group('SlidesPresentationWidget', () {
    testWidgets('renders a plot inside a slide and closes back to chat', (tester) async {
      var closed = false;
      await tester.pumpWidget(buildApp(SlidesPresentationWidget(
        blocks: [slideBlock(content: '```area Growth\nx | y\n1 | 2\n2 | 4\n```')],
        onClose: () => closed = true,
      )));
      await tester.pumpAndSettle();
      expect(find.text('Growth'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      expect(closed,isTrue);
    });

    testWidgets('F10 brings hidden controls back (#3862)', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(blocks: [slideBlock(content: 'Hello')]),
      ));
      await tester.pumpAndSettle();

      // An empty part of the slide: the text itself takes taps.
      await tester.tapAt(const Offset(400, 400));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.close), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.close), findsOneWidget);
    });

    testWidgets('renders slide content', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock(content: 'Hello World')],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Hello World'), findsOneWidget);
    });

    testWidgets('quiz answered in a slide reports verdict and answer once',
        (tester) async {
      final reported = <(bool?, String)>[];
      await tester.pumpWidget(buildApp(SlidesPresentationWidget(
        blocks: [
          LessonBlock(
            id: 'quiz-1',
            subjectId: 'subj-1',
            lessonId: 'lesson-1',
            type: LessonBlockType.quiz,
            content: 'Capital of France?',
            answerKey: 'Paris',
            options: const ['Paris', 'Rome'],
          ),
        ],
        onAnswered: (block, isCorrect, answer) {
          expect(block.id, 'quiz-1');
          reported.add((isCorrect, answer));
        },
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Paris'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      // One submit must be reported exactly once, with what was answered:
      // the slides view used to drop both (#3775).
      expect(reported, [(true, 'Paris')]);
    });

    testWidgets('shows page indicator', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Slide 1'),
            slideBlock(content: 'Slide 2'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('shows close button', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock()],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close), findsOneWidget);
    });

    testWidgets('shows full-screen toggle button', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock()],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    });

    testWidgets('shows thumbnail grid button', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock()],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.grid_view), findsOneWidget);
    });

    testWidgets('reduced motion jumps immediately for arrows and thumbnails',
        (tester) async {
      await tester.pumpWidget(buildApp(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SlidesPresentationWidget(
            blocks: [
              slideBlock(content: 'First slide'),
              slideBlock(content: 'Second slide'),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();

      double? page() =>
          tester.widget<PageView>(find.byType(PageView)).controller!.page;

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      expect(page(), 1);
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pump();
      expect(page(), 0);

      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2'));
      await tester.pump();
      expect(page(), 1);
      await tester.pumpAndSettle();
      expect(find.text('Second slide'), findsOneWidget);
    });

    testWidgets('navigates to next slide', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'First slide'),
            slideBlock(content: 'Second slide'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('First slide'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();

      expect(find.text('Second slide'), findsOneWidget);
      expect(find.text('2 / 2'), findsOneWidget);
    });

    testWidgets('navigates to previous slide', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'First slide'),
            slideBlock(content: 'Second slide'),
          ],
          initialIndex: 1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Second slide'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();

      expect(find.text('First slide'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('close button pops navigator', (tester) async {
      final observer = NavigatorObserver();
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SlidesPresentationWidget(
                      blocks: [slideBlock()],
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
        navigatorObservers: [observer],
      ));

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('toggling controls shows and hides top/bottom bars', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock()],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);

      await tester.tap(find.byType(InteractiveViewer));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byIcon(Icons.fullscreen), findsNothing);

      await tester.tap(find.byType(InteractiveViewer));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    });

    testWidgets('thumbnail grid button opens grid view', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Slide 1'),
            slideBlock(content: 'Slide 2'),
            slideBlock(content: 'Slide 3'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pumpAndSettle();

      expect(find.byType(GridView), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('tapping thumbnail navigates to that slide', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Slide A'),
            slideBlock(content: 'Slide B'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pumpAndSettle();

      expect(find.byType(GridView), findsOneWidget);

      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
      await tester.pump();

      expect(find.text('Slide B'), findsOneWidget);
    });

    testWidgets('thumbnail can be focused and activated with the keyboard',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Slide A'),
            slideBlock(content: 'Slide B'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pumpAndSettle();

      // Tab reaches the grid's back button first, then each thumbnail in order.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(GridView), findsNothing);
      expect(find.text('Slide B'), findsOneWidget);
    });

    testWidgets('thumbnail exposes button semantics with a slide label',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Slide A'),
            slideBlock(content: 'Slide B'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pumpAndSettle();

      final first = tester.getSemantics(find.bySemanticsLabel('Slide 1'));
      expect(first.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(first.getSemanticsData().flagsCollection.isSelected,
          equals(Tristate.isTrue));

      final second = tester.getSemantics(find.bySemanticsLabel('Slide 2'));
      expect(second.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(second.getSemanticsData().flagsCollection.isSelected,
          equals(Tristate.isFalse));

      handle.dispose();
    });

    testWidgets('back button from grid returns to presentation', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock(content: 'Slide 1')],
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pumpAndSettle();

      expect(find.byType(GridView), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.byType(GridView), findsNothing);
      expect(find.byIcon(Icons.close), findsOneWidget);
    });

    testWidgets('slide progress shows current share of the deck', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'S1'),
            slideBlock(content: 'S2'),
            slideBlock(content: 'S3'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value,closeTo(1 / 3,.001));
    });

    testWidgets('previous button is disabled on first slide', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Slide 1'),
            slideBlock(content: 'Slide 2'),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      final prevIcon = tester.widget<Icon>(find.byIcon(Icons.chevron_left));
      final prevButton = tester.widget<IconButton>(
        find.ancestor(of: find.byWidget(prevIcon), matching: find.byType(IconButton)),
      );
      expect(prevButton.onPressed, isNull);
    });

    testWidgets('next button is disabled on last slide', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Slide 1'),
            slideBlock(content: 'Slide 2'),
          ],
          initialIndex: 1,
        ),
      ));
      await tester.pumpAndSettle();

      final nextIcon = tester.widget<Icon>(find.byIcon(Icons.chevron_right));
      final nextButton = tester.widget<IconButton>(
        find.ancestor(of: find.byWidget(nextIcon), matching: find.byType(IconButton)),
      );
      expect(nextButton.onPressed, isNull);
    });

    testWidgets('InteractiveViewer wraps slide content', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock(content: 'Zoomable content')],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(InteractiveViewer), findsOneWidget);
    });

    testWidgets('single slide shows 1/1 indicator', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [slideBlock(content: 'Only slide')],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('1 / 1'), findsOneWidget);
    });

    testWidgets('thumbnail grid shows slide type icons', (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(
          blocks: [
            slideBlock(content: 'Concept', slideType: SlideType.concept),
            slideBlock(content: 'Formula', slideType: SlideType.formula),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.grid_view));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.lightbulb_outline), findsOneWidget);
      expect(find.byIcon(Icons.functions), findsOneWidget);
    });

    testWidgets('fullscreen and grid buttons have localized tooltips',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(blocks: [slideBlock(content: 'Hello World')]),
      ));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Full screen'), findsOneWidget);
      expect(find.byTooltip('Slide grid'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
    });

    testWidgets('tooltips are localized in Spanish', (tester) async {
      final l10nEs = AppLocalizationsEs();
      await tester.pumpWidget(
        buildApp(
          SlidesPresentationWidget(blocks: [slideBlock(content: 'Hola')]),
          locale: const Locale('es'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip(l10nEs.fullScreenTooltip), findsOneWidget);
      expect(find.byTooltip(l10nEs.slideGridTooltip), findsOneWidget);
      expect(find.byTooltip('Full screen'), findsNothing);
      expect(find.byTooltip('Slide grid'), findsNothing);
    });
  });

  group('SlidesPresentationWidget system UI', () {
    late List<MethodCall> chromeCalls;

    void mockSystemChrome(WidgetTester tester, {bool fail = false}) {
      chromeCalls = [];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIMode' ||
              call.method == 'SystemChrome.setPreferredOrientations') {
            chromeCalls.add(call);
            if (fail) {
              throw PlatformException(code: 'unavailable');
            }
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
    }

    testWidgets('entering and leaving fullscreen applies and restores chrome',
        (tester) async {
      mockSystemChrome(tester);
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(blocks: [slideBlock()]),
      ));
      await tester.pumpAndSettle();
      chromeCalls.clear();

      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pumpAndSettle();

      expect(
        chromeCalls.map((call) => call.method),
        [
          'SystemChrome.setEnabledSystemUIMode',
          'SystemChrome.setPreferredOrientations',
        ],
      );
      expect(chromeCalls.first.arguments, 'SystemUiMode.immersiveSticky');
      expect(chromeCalls.last.arguments, isNotEmpty);

      chromeCalls.clear();
      await tester.tap(find.byIcon(Icons.fullscreen_exit));
      await tester.pumpAndSettle();

      expect(
        chromeCalls.map((call) => call.method),
        [
          'SystemChrome.setEnabledSystemUIMode',
          'SystemChrome.setPreferredOrientations',
        ],
      );
      expect(chromeCalls.first.arguments, 'SystemUiMode.edgeToEdge');
      expect(chromeCalls.last.arguments, isEmpty);
    });

    testWidgets('disposing while fullscreen restores chrome', (tester) async {
      mockSystemChrome(tester);
      await tester.pumpWidget(buildApp(
        SlidesPresentationWidget(blocks: [slideBlock()]),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pumpAndSettle();
      chromeCalls.clear();

      await tester.pumpWidget(buildApp(const SizedBox.shrink()));
      await tester.pump();

      expect(
        chromeCalls.map((call) => call.method),
        [
          'SystemChrome.setEnabledSystemUIMode',
          'SystemChrome.setPreferredOrientations',
        ],
      );
      expect(chromeCalls.first.arguments, 'SystemUiMode.edgeToEdge');
      expect(chromeCalls.last.arguments, isEmpty);
    });

    testWidgets('platform failures are logged, not left unhandled',
        (tester) async {
      mockSystemChrome(tester, fail: true);
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };

      try {
        await tester.pumpWidget(buildApp(
          SlidesPresentationWidget(blocks: [slideBlock()]),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.fullscreen));
        await tester.pumpAndSettle();
        // Leave fullscreen so dispose has nothing to restore after the
        // debugPrint capture is removed.
        await tester.tap(find.byIcon(Icons.fullscreen_exit));
        await tester.pumpAndSettle();
      } finally {
        debugPrint = originalDebugPrint;
      }

      expect(tester.takeException(), isNull);
      expect(
        logs,
        anyElement(contains('Failed to enter full-screen system UI')),
      );
    });
  });
}
