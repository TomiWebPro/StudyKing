import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/dashboard/presentation/widgets/dashboard_nav_card.dart';

void main() {
  group('DashboardNavCard', () {
    Widget buildApp(DashboardNavCard card) {
      return MaterialApp(
        home: Scaffold(body: card),
      );
    }

    testWidgets('renders title and subtitle', (tester) async {
      await tester.pumpWidget(buildApp(
        DashboardNavCard(
          icon: Icons.school,
          iconColor: Colors.blue,
          title: 'Study',
          subtitle: 'Track your progress',
          onTap: () {},
        ),
      ));

      expect(find.text('Study'), findsOneWidget);
      expect(find.text('Track your progress'), findsOneWidget);
    });

    testWidgets('renders the provided icon', (tester) async {
      await tester.pumpWidget(buildApp(
        DashboardNavCard(
          icon: Icons.school,
          iconColor: Colors.blue,
          title: 'Subjects',
          subtitle: 'Manage subjects',
          onTap: () {},
        ),
      ));

      expect(find.byIcon(Icons.school), findsOneWidget);
    });

    testWidgets('renders chevron right icon', (tester) async {
      await tester.pumpWidget(buildApp(
        DashboardNavCard(
          icon: Icons.book,
          iconColor: Colors.green,
          title: 'Library',
          subtitle: 'Browse resources',
          onTap: () {},
        ),
      ));

      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('triggers onTap when tapped', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(buildApp(
        DashboardNavCard(
          icon: Icons.settings,
          iconColor: Colors.grey,
          title: 'Settings',
          subtitle: 'Configure app',
          onTap: () => tapped = true,
        ),
      ));

      await tester.tap(find.text('Settings'));
      expect(tapped, isTrue);
    });

    testWidgets('disabled card paints no chevron and is not a button', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildApp(
        DashboardNavCard(
          icon: Icons.book,
          iconColor: Colors.green,
          title: 'Library',
          subtitle: 'Browse resources',
          onTap: null,
        ),
      ));

      // A disabled row must not promise navigation it cannot perform.
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      final data = tester
          .getSemantics(find.bySemanticsLabel('Library, Browse resources'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isFalse);
      expect(data.hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });

    testWidgets('enabled card paints the chevron and is a button', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(buildApp(
        DashboardNavCard(
          icon: Icons.book,
          iconColor: Colors.green,
          title: 'Library',
          subtitle: 'Browse resources',
          onTap: () {},
        ),
      ));

      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      final data = tester
          .getSemantics(find.bySemanticsLabel('Library, Browse resources'))
          .getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    testWidgets('is tappable via Semantics', (tester) async {
      int tapCount = 0;
      await tester.pumpWidget(buildApp(
        DashboardNavCard(
          icon: Icons.home,
          iconColor: Colors.red,
          title: 'Home',
          subtitle: 'Dashboard',
          onTap: () => tapCount++,
        ),
      ));

      // Tap the card via its Semantics label
      await tester.tap(find.bySemanticsLabel('Home, Dashboard'));
      expect(tapCount, 1);
    });

    testWidgets('desktop card at 2.0x text scale does not overflow', (
      tester,
    ) async {
      // 1200x120 is the desktop golden canvas: at 2.0x the two-line text
      // block is taller than the card content box unless it is bounded.
      tester.view.physicalSize = const Size(1200, 120);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: DashboardNavCard(
              icon: Icons.school,
              iconColor: Colors.blue,
              title: 'Study',
              subtitle: 'Track your progress',
              onTap: () {},
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Study'), findsOneWidget);
      expect(find.text('Track your progress'), findsOneWidget);
    });
  });
}
