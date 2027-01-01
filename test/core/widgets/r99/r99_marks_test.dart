import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/empty_state_widget.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/core/widgets/section_header.dart';

Widget _app(ThemeData theme, Widget child) => MaterialApp(
  theme: theme,
  home: Scaffold(body: child),
);

void main() {
  const header = SectionHeader(icon: Icons.school, title: 'Recent work');

  testWidgets('section headers are set in camel in the 1999 interface', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(AppTheme.archive1999Theme(brightness: Brightness.dark), header),
    );

    expect(find.byType(R99Heading), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Recent work')).style!.color,
      R99Style.night.camel,
    );
    final node = tester.getSemantics(find.text('Recent work'));
    expect(node.label, 'Recent work');
    expect(node.headingLevel, 2);
    handle.dispose();
  });

  testWidgets('section headers are unchanged in the regular interface', (
    tester,
  ) async {
    await tester.pumpWidget(_app(AppTheme.lightTheme(), header));

    expect(find.byType(R99Heading), findsNothing);
    expect(find.text('Recent work'), findsOneWidget);
  });

  testWidgets('waiting is a diamond that dims, and stands still on request', (
    tester,
  ) async {
    Widget waiting({required bool still}) => _app(
      AppTheme.archive1999Theme(brightness: Brightness.dark),
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: const LoadingIndicator(),
        ),
      ),
    );
    await tester.pumpWidget(waiting(still: false));
    expect(find.byType(R99Pulse), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(waiting(still: true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('an empty page carries a star and keeps its action', (
    tester,
  ) async {
    var acted = 0;
    await tester.pumpWidget(
      _app(
        AppTheme.archive1999Theme(brightness: Brightness.light),
        EmptyStateWidget(
          icon: Icons.history,
          title: 'No sessions yet',
          actionLabel: 'Start',
          onAction: () => acted++,
        ),
      ),
    );
    expect(find.byType(R99StarMark), findsOneWidget);
    expect(find.byIcon(Icons.history), findsNothing);
    await tester.tap(find.text('Start'));
    expect(acted, 1);
  });

  testWidgets('the wordmark is decoration beside named pages', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        AppTheme.archive1999Theme(brightness: Brightness.dark),
        const R99Wordmark(style: R99Style.night),
      ),
    );
    expect(find.text('Study'), findsOneWidget);
    expect(find.bySemanticsLabel('Study'), findsNothing);
    handle.dispose();
  });
}
