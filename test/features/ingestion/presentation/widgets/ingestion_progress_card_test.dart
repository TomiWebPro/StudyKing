import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/ingestion/presentation/widgets/ingestion_progress_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  Widget buildCard({
    int stageIndex = 0,
    int totalStages = 6,
    String stageDescription = 'Extracting text',
    int elapsedSeconds = 0,
    bool isCancelling = false,
    VoidCallback? onCancel,
  }) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: IngestionProgressCard(
          stageIndex: stageIndex,
          totalStages: totalStages,
          stageDescription: stageDescription,
          elapsedSeconds: elapsedSeconds,
          isCancelling: isCancelling,
          onCancel: onCancel ?? () {},
        ),
      ),
    );
  }

  List<SemanticsNode> liveRegionNodes(WidgetTester tester) {
    final nodes = <SemanticsNode>[];
    void visit(SemanticsNode node) {
      if (node.getSemanticsData().flagsCollection.isLiveRegion) nodes.add(node);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(
      tester
          .binding
          .renderViews
          .first
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    return nodes;
  }

  List<String> liveRegionLabels(WidgetTester tester) => [
    for (final node in liveRegionNodes(tester)) node.getSemanticsData().label,
  ];

  testWidgets(
    'announces one live-region label per stage, never the elapsed time',
    (tester) async {
      final handle = tester.ensureSemantics();

      await tester.pumpWidget(
        buildCard(
          stageIndex: 0,
          stageDescription: 'Extracting text',
          elapsedSeconds: 0,
        ),
      );

      final stageOne = '${l10n.progressStageLabel(1, 6)} — Extracting text';
      expect(liveRegionLabels(tester), [stageOne]);

      // An elapsed tick alone (same stage, later seconds) must not change the
      // announced label - the elapsed text lives outside the live region.
      await tester.pumpWidget(
        buildCard(
          stageIndex: 0,
          stageDescription: 'Extracting text',
          elapsedSeconds: 42,
        ),
      );
      expect(liveRegionLabels(tester), [
        stageOne,
      ], reason: 'elapsed seconds must never re-announce the stage');
      expect(find.text(l10n.processingElapsed(42)), findsOneWidget);
      expect(stageOne, isNot(contains(l10n.processingElapsed(42))));

      // A stage change announces exactly once with the new stage label.
      await tester.pumpWidget(
        buildCard(
          stageIndex: 1,
          stageDescription: 'Generating questions',
          elapsedSeconds: 43,
        ),
      );
      final stageTwo =
          '${l10n.progressStageLabel(2, 6)} — Generating questions';
      expect(liveRegionLabels(tester), [stageTwo]);
      expect(liveRegionLabels(tester), isNot(contains(stageOne)));

      handle.dispose();
    },
  );

  testWidgets(
    'cancel button reports the tap and is disabled while cancelling',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(buildCard(onCancel: () => taps++));

      await tester.tap(find.text(l10n.cancel));
      expect(taps, 1);

      await tester.pumpWidget(buildCard(isCancelling: true, onCancel: () {}));
      expect(find.widgetWithText(TextButton, l10n.cancelling), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, l10n.cancelling),
            )
            .onPressed,
        isNull,
      );
    },
  );
}
