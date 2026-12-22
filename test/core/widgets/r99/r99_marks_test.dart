import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/section_header.dart';

Widget _app(ThemeData theme, Widget child) => MaterialApp(
  theme: theme,
  home: Scaffold(body: child),
);

void main() {
  const header = SectionHeader(icon: Icons.school, title: 'Recent work');

  testWidgets('section headers become wide capitals in the 1999 interface', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(AppTheme.archive1999Theme(brightness: Brightness.dark), header),
    );

    expect(find.byType(R99Heading), findsOneWidget);
    expect(find.text('RECENT WORK'), findsOneWidget);
    // Capitals are a look: a screen reader still gets the title as written.
    final node = tester.getSemantics(find.text('RECENT WORK'));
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
}
