import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/widgets/n77/n77_arrival.dart';
import 'package:studyking/core/widgets/r99/r99_rewind.dart';
import 'package:studyking/core/widgets/r99/r99_stage.dart';
import 'package:studyking/features/settings/presentation/widgets/experimental_ui_section.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Holds the two settings the way the settings screen does.
class _Host extends StatefulWidget {
  const _Host({
    required this.enabled,
    required this.selected,
    required this.highContrast,
  });

  final bool enabled;
  final AppUiStyle selected;
  final bool highContrast;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late bool enabled = widget.enabled;
  late AppUiStyle selected = widget.selected;

  @override
  Widget build(BuildContext context) => ExperimentalUiSection(
    enabled: enabled,
    selected: selected,
    highContrast: widget.highContrast,
    onEnabledChanged: (value) => setState(() => enabled = value),
    onStyleSelected: (style) => setState(() => selected = style),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  bool enabled = false,
  AppUiStyle selected = AppUiStyle.standard,
  bool highContrast = false,
  bool still = true,
  double textScale = 1,
  Size size = const Size(800, 900),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: still,
          textScaler: TextScaler.linear(textScale),
        ),
        child: R99Stage(child: child!),
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: _Host(
            enabled: enabled,
            selected: selected,
            highContrast: highContrast,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The name of the style; the picture above it has the year on its wall too.
final Finder _archiveName = find.text('1999').last;

final Finder _cityName = find.text('2077').last;

_HostState _host(WidgetTester tester) => tester.state(find.byType(_Host));

void main() {
  testWidgets('the styles stay out of sight until the mode is on', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('1999'), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Standard'), findsOneWidget);
    expect(_archiveName, findsOneWidget);
    expect(_cityName, findsOneWidget);
  });

  testWidgets('turning the mode on does not change the interface by itself', (
    tester,
  ) async {
    await _pump(tester, still: false);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(_host(tester).selected, AppUiStyle.standard);
    expect(find.byType(R99Rewind), findsNothing);
  });

  testWidgets('picking 1999 stores it behind the rewind', (tester) async {
    await _pump(tester, enabled: true, still: false);
    await tester.tap(_archiveName);
    await tester.pump();
    await tester.pump();
    expect(find.byType(R99Rewind), findsOneWidget);
    expect(_host(tester).selected, AppUiStyle.standard);

    await tester.pump(R99Rewind.length * 0.3);
    expect(_host(tester).selected, AppUiStyle.archive1999);

    await tester.pump(R99Rewind.length);
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
  });

  testWidgets('picking 2077 stores it behind the way into it', (tester) async {
    await _pump(tester, enabled: true, still: false);
    await tester.tap(_cityName);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    expect(find.byType(N77Arrival), findsOneWidget);
    expect(find.byType(R99Rewind), findsNothing);
    expect(_host(tester).selected, AppUiStyle.standard);

    Future<void> run(int frames) async {
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    await run(20);
    expect(_host(tester).selected, AppUiStyle.city2077);
    await run(130);
    expect(find.byType(N77Arrival), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion it is stored at once', (tester) async {
    await _pump(tester, enabled: true);
    await tester.tap(_archiveName);
    await tester.pump();

    expect(_host(tester).selected, AppUiStyle.archive1999);
    expect(find.byType(R99Rewind), findsNothing);
    expect(find.text('Replay the opening'), findsNothing);
  });

  testWidgets('with reduced motion 2077 is there at once too', (tester) async {
    await _pump(tester, enabled: true);
    await tester.tap(_cityName);
    await tester.pump();

    expect(_host(tester).selected, AppUiStyle.city2077);
    expect(find.byType(N77Arrival), findsNothing);
  });

  testWidgets('going back to standard needs no ceremony', (tester) async {
    await _pump(
      tester,
      enabled: true,
      selected: AppUiStyle.archive1999,
      still: false,
    );
    await tester.tap(find.text('Standard'));
    await tester.pump();

    expect(_host(tester).selected, AppUiStyle.standard);
    expect(find.byType(R99Rewind), findsNothing);
  });

  testWidgets('high contrast is explained and never plays the rewind', (
    tester,
  ) async {
    await _pump(tester, enabled: true, highContrast: true, still: false);
    expect(find.textContaining('High Contrast Mode is on'), findsOneWidget);

    await tester.tap(_archiveName);
    await tester.pump();
    expect(_host(tester).selected, AppUiStyle.archive1999);
    expect(find.byType(R99Rewind), findsNothing);
    expect(find.text('Replay the opening'), findsNothing);
  });

  testWidgets('the opening can be replayed', (tester) async {
    await _pump(
      tester,
      enabled: true,
      selected: AppUiStyle.archive1999,
      still: false,
    );
    await tester.tap(find.text('Replay the opening'));
    await tester.pump();

    expect(find.byType(R99Rewind), findsOneWidget);
    await tester.pump(R99Rewind.length);
    await tester.pump();
    expect(_host(tester).selected, AppUiStyle.archive1999);
  });

  testWidgets('the choice is exposed as a radio group', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, enabled: true);

    expect(
      tester.getSemantics(find.text('Standard')),
      isSemantics(isInMutuallyExclusiveGroup: true, isChecked: true),
    );
    expect(
      tester.getSemantics(_archiveName),
      isSemantics(
        isInMutuallyExclusiveGroup: true,
        isChecked: false,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await _pump(
      tester,
      enabled: true,
      highContrast: true,
      textScale: 2,
      size: const Size(320, 1600),
    );
    expect(tester.takeException(), isNull);
  });
}
