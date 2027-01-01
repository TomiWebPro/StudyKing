// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/presentation/widgets/topic_selection_sheet.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('TopicSelectionSheet', () {
    testWidgets('renders topic list', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        TopicSelectionSheet(
          topics: {'topic-algebra': 'Algebra', 'topic-geometry': 'Geometry'},
          onTopicSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
    });

    testWidgets('calls onTopicSelected with topic id when topic tapped', (tester) async {
      String? selected;
      await tester.pumpWidget(_buildTestApp(
        TopicSelectionSheet(
          topics: {'topic-algebra': 'Algebra'},
          onTopicSelected: (t) => selected = t,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algebra'));
      await tester.pumpAndSettle();

      expect(selected, 'topic-algebra');
    });

    testWidgets('shows topic icon for each item', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        TopicSelectionSheet(
          topics: {'topic-algebra': 'Algebra', 'topic-geometry': 'Geometry'},
          onTopicSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.topic), findsNWidgets(2));
    });

    testWidgets('renders select topic title', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        TopicSelectionSheet(
          topics: {'topic-algebra': 'Algebra'},
          onTopicSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Select Topic'), findsOneWidget);
    });

    testWidgets('renders empty topics list gracefully', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        TopicSelectionSheet(
          topics: <String, String>{},
          onTopicSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Select Topic'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('sheet with 20 topics scrolls to and selects last topic',
        (tester) async {
      String? selected;
      final topics = {
        for (var i = 1; i <= 20; i++) 'topic-$i': 'Topic $i',
      };
      await tester.pumpWidget(_buildTestApp(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              TopicSelectionSheet.show(
                context,
                topics: topics,
                onTopicSelected: (t) => selected = t,
              );
            },
            child: const Text('Show Sheet'),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show Sheet'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Select Topic'), findsOneWidget);

      await tester.ensureVisible(find.text('Topic 20'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Topic 20'));
      await tester.pumpAndSettle();

      expect(selected, 'topic-20');
    });

    testWidgets('static show displays bottom sheet', (tester) async {
      String? selected;
      await tester.pumpWidget(_buildTestApp(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              TopicSelectionSheet.show(
                context,
                topics: {'topic-algebra': 'Algebra', 'topic-geometry': 'Geometry'},
                onTopicSelected: (t) => selected = t,
              );
            },
            child: const Text('Show Sheet'),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Select Topic'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);

      await tester.tap(find.text('Geometry'));
      await tester.pumpAndSettle();

      expect(selected, 'topic-geometry');
    });
  });
}
