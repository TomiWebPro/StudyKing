import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/dashboard/presentation/widgets/learning_insights_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

final _l10n = AppLocalizationsEn();
final _l10nEs = AppLocalizationsEs();

Widget _wrap(
  Map<String, dynamic>? insights, {
  Locale locale = const Locale('en'),
  double textScale = 1.0,
  double width = 800,
}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: LearningInsightsCard(insights: insights)),
        ),
      ),
    );

void main() {
  group('LearningInsightsCard', () {
    testWidgets('renders nothing when insights are null', (tester) async {
      await tester.pumpWidget(_wrap(null));
      expect(find.text(_l10n.learningStyleInsightsTitle), findsNothing);
    });

    testWidgets('renders nothing when hasData is false', (tester) async {
      await tester.pumpWidget(_wrap({'hasData': false}));
      expect(find.text(_l10n.learningStyleInsightsTitle), findsNothing);
    });

    testWidgets('renders insights when hasData is true', (tester) async {
      await tester.pumpWidget(_wrap({
        'hasData': true,
        'preferredBlockType': 'quiz',
        'optimalSessionMinutes': 40,
        'prefersVisual': true,
        'srEffectiveness': 0.3,
      }));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.learningStyleInsightsTitle), findsOneWidget);
      expect(find.text(_l10n.preferredContentLabel), findsOneWidget);
      expect(find.text(_l10n.blockTypeQuiz), findsOneWidget);
      expect(find.text('QUIZ'), findsNothing);
      expect(find.text(_l10n.optimalSessionLabel), findsOneWidget);
      expect(find.text(_l10n.minutesValue(40)), findsOneWidget);
      expect(find.text(_l10n.visualLearnerLabel), findsOneWidget);
      expect(find.text(_l10n.yesLabel), findsOneWidget);
    });

    testWidgets('shows spaced repetition row when effectiveness > 0.5', (tester) async {
      await tester.pumpWidget(_wrap({
        'hasData': true,
        'preferredBlockType': 'exercise',
        'optimalSessionMinutes': 25,
        'prefersVisual': false,
        'srEffectiveness': 0.9,
      }));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.spacedRepetition), findsOneWidget);
      expect(find.text(_l10n.highlyEffectiveLabel), findsOneWidget);
    });

    testWidgets('renders localized strings in Spanish locale', (tester) async {
      await tester.pumpWidget(
        _wrap({
          'hasData': true,
          'preferredBlockType': 'quiz',
          'optimalSessionMinutes': 40,
          'prefersVisual': true,
          'srEffectiveness': 0.9,
        }, locale: const Locale('es')),
      );
      await tester.pumpAndSettle();
      expect(find.text(_l10nEs.learningStyleInsightsTitle), findsOneWidget);
      expect(find.text(_l10nEs.preferredContentLabel), findsOneWidget);
      expect(find.text(_l10nEs.blockTypeQuiz), findsOneWidget);
      expect(find.text('QUIZ'), findsNothing);
      expect(find.text(_l10nEs.optimalSessionLabel), findsOneWidget);
      expect(find.text(_l10nEs.minutesValue(40)), findsOneWidget);
      expect(find.text(_l10nEs.visualLearnerLabel), findsOneWidget);
      expect(find.text(_l10nEs.yesLabel), findsOneWidget);
      expect(find.text(_l10nEs.spacedRepetition), findsOneWidget);
      expect(find.text(_l10nEs.highlyEffectiveLabel), findsOneWidget);
      // The old hardcoded English strings must no longer appear.
      expect(find.text('Learning Style Insights'), findsNothing);
      expect(find.text('Optimal Session'), findsNothing);
      expect(find.text('40 minutes'), findsNothing);
    });

    for (final scale in [1.5, 2.0]) {
      testWidgets('does not overflow at ${scale}x text scale with Spanish labels on a narrow surface', (tester) async {
        await tester.pumpWidget(
          _wrap(
            {
              'hasData': true,
              'preferredBlockType': 'exercise',
              'optimalSessionMinutes': 25,
              'prefersVisual': true,
              'srEffectiveness': 0.9,
            },
            locale: const Locale('es'),
            textScale: scale,
            width: 240,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(_l10nEs.learningStyleInsightsTitle), findsOneWidget);
      });
    }

    testWidgets('minutes value uses singular plural form for one minute', (tester) async {
      await tester.pumpWidget(_wrap({
        'hasData': true,
        'preferredBlockType': 'exercise',
        'optimalSessionMinutes': 1,
        'prefersVisual': false,
        'srEffectiveness': 0.0,
      }));
      await tester.pumpAndSettle();
      expect(find.text(_l10n.minutesValue(1)), findsOneWidget);
      expect(find.text('1 minute'), findsOneWidget);
    });

    // #379 (e): the persisted block-type key must render as a localized label
    // in every supported locale, not as a raw upper-cased English token.
    testWidgets('localizes every stored preferred block type', (tester) async {
      final enLabels = {
        'text': _l10n.blockTypeText,
        'visual': _l10n.blockTypeVisual,
        'explanation': _l10n.blockTypeExplanation,
        'example': _l10n.blockTypeExample,
        'exercise': _l10n.blockTypeExercise,
        'slide': _l10n.blockTypeSlide,
        'quiz': _l10n.blockTypeQuiz,
        'summary': _l10n.blockTypeSummary,
        'analogy': _l10n.blockTypeAnalogy,
      };
      final esLabels = {
        'text': _l10nEs.blockTypeText,
        'visual': _l10nEs.blockTypeVisual,
        'explanation': _l10nEs.blockTypeExplanation,
        'example': _l10nEs.blockTypeExample,
        'exercise': _l10nEs.blockTypeExercise,
        'slide': _l10nEs.blockTypeSlide,
        'quiz': _l10nEs.blockTypeQuiz,
        'summary': _l10nEs.blockTypeSummary,
        'analogy': _l10nEs.blockTypeAnalogy,
      };

      for (final entry in enLabels.entries) {
        await tester.pumpWidget(_wrap({
          'hasData': true,
          'preferredBlockType': entry.key,
        }));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget, reason: entry.key);
        expect(find.text(entry.key.toUpperCase()), findsNothing, reason: entry.key);

        await tester.pumpWidget(_wrap({
          'hasData': true,
          'preferredBlockType': entry.key,
        }, locale: const Locale('es')));
        await tester.pumpAndSettle();
        expect(find.text(esLabels[entry.key]!), findsOneWidget, reason: entry.key);
      }
    });

    testWidgets('unknown legacy block type keeps the raw upper-cased label',
        (tester) async {
      await tester.pumpWidget(_wrap({
        'hasData': true,
        'preferredBlockType': 'legacy_type',
      }));
      await tester.pumpAndSettle();
      expect(find.text('LEGACY_TYPE'), findsOneWidget);
    });
  });
}
