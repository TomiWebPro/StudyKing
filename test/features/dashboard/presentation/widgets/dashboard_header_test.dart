import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/dashboard/presentation/widgets/dashboard_header.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void _noop() {}

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(body: child),
  );
}

void main() {
  group('DashboardHeader', () {
    testWidgets('renders one app bar', (tester) async {
      await tester.pumpWidget(_buildTestApp(DashboardHeader(onExportTap: _noop)));
      await tester.pumpAndSettle();

      expect(find.byType(AppBar), findsOneWidget);
    });

    testWidgets('renders study dashboard title text', (tester) async {
      await tester.pumpWidget(_buildTestApp(DashboardHeader(onExportTap: _noop)));
      await tester.pumpAndSettle();

      expect(find.text('Study Dashboard'), findsOneWidget);
    });

    testWidgets('renders export icon button', (tester) async {
      await tester.pumpWidget(_buildTestApp(DashboardHeader(onExportTap: _noop)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
    });

    testWidgets('renders settings icon button', (tester) async {
      await tester.pumpWidget(_buildTestApp(DashboardHeader(onExportTap: _noop)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    });

    testWidgets('help is reachable from the compact overflow menu', (tester) async {
      await tester.pumpWidget(_buildTestApp(DashboardHeader(onExportTap: _noop)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.help_outline), findsNothing);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
    });

    testWidgets('onExportTap callback is called when export button tapped', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(_buildTestApp(
        DashboardHeader(onExportTap: () => tapped = true),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.file_download_outlined));
      expect(tapped, isTrue);
    });

    testWidgets('desktop exposes all actions without a menu', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildTestApp(DashboardHeader(onExportTap: _noop)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
    });
  });
}
