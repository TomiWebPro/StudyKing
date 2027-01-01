import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/widgets/n77/n77_nav.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/splash_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildApp({
  String? message,
  TextScaler? textScaler,
  AppUiStyle interface = AppUiStyle.standard,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => MediaQuery(
        data: textScaler == null
            ? MediaQuery.of(context)
            : MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: SplashScreen(message: message, interface: interface),
      ),
    ),
  );
}

void main() {
  testWidgets('SplashScreen opens on the 1999 wordmark', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_buildApp(interface: AppUiStyle.archive1999));
    await tester.pump();

    expect(find.byType(R99Wordmark), findsOneWidget);
    expect(find.byIcon(Icons.school), findsNothing);
    expect(find.bySemanticsLabel(RegExp('StudyKing')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('SplashScreen opens on the 2077 wordmark', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_buildApp(interface: AppUiStyle.city2077));
    await tester.pump();

    expect(find.byType(N77Wordmark), findsOneWidget);
    expect(find.byIcon(Icons.school), findsNothing);
    expect(find.bySemanticsLabel(RegExp('StudyKing')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('SplashScreen renders app name and icon', (tester) async {
    await tester.pumpWidget(_buildApp());
    await tester.pump();

    expect(find.byIcon(Icons.school), findsOneWidget);
    expect(find.text('StudyKing'), findsOneWidget);
    expect(find.text('AI-Native Learning Companion'), findsOneWidget);
  });

  testWidgets('SplashScreen shows loading indicator', (tester) async {
    await tester.pumpWidget(_buildApp());
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('SplashScreen shows optional message', (tester) async {
    await tester.pumpWidget(_buildApp(message: 'Initializing...'));
    await tester.pump();

    expect(find.text('Initializing...'), findsOneWidget);
  });

  testWidgets('SplashScreen hides message when not provided', (tester) async {
    await tester.pumpWidget(_buildApp());
    await tester.pump();

    expect(find.text('Initializing...'), findsNothing);
  });

  group('SplashScreen short viewport at large text scale (#2525)', () {
    Future<void> pumpAt(
      WidgetTester tester,
      Size size, {
      TextScaler textScaler = const TextScaler.linear(2.0),
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildApp(textScaler: textScaler));
      await tester.pump();
    }

    testWidgets('320x640 at text scale 2.0 renders without overflow',
        (tester) async {
      await pumpAt(tester, const Size(320, 640));

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'short split-screen height at text scale 2.0 scrolls instead of '
        'overflowing', (tester) async {
      await pumpAt(tester, const Size(320, 320));

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });
}
