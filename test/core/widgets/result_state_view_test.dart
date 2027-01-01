import 'dart:ui' show SemanticsFlag;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/core/widgets/result_state_view.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _app(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('ResultStateView', () {
    testWidgets('renders the loading builder while the result is null',
        (tester) async {
      await tester.pumpWidget(_app(ResultStateView<int>(
        result: null,
        dataBuilder: (data) => Text('data $data'),
        emptyBuilder: () => const Text('empty'),
      )));

      expect(find.byType(LoadingIndicator), findsOneWidget);
    });

    testWidgets('renders the empty builder for a successful empty payload',
        (tester) async {
      await tester.pumpWidget(_app(ResultStateView<List<int>>(
        result: Result.success(const []),
        isEmpty: (data) => data.isEmpty,
        dataBuilder: (data) => Text('data ${data.length}'),
        emptyBuilder: () => const Text('empty'),
      )));

      expect(find.text('empty'), findsOneWidget);
      expect(find.textContaining('data'), findsNothing);
    });

    testWidgets('renders error with retry on failure, never the empty state',
        (tester) async {
      var retries = 0;
      await tester.pumpWidget(_app(ResultStateView<List<int>>(
        result: Result.failure('box closed'),
        isEmpty: (data) => data.isEmpty,
        errorTitle: 'Could not load topics.',
        onRetry: () => retries++,
        dataBuilder: (data) => Text('data ${data.length}'),
        emptyBuilder: () => const Text('empty'),
      )));

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('Could not load topics.'), findsOneWidget);
      expect(find.text('empty'), findsNothing);

      await tester.tap(find.text('Retry'));
      expect(retries, 1);
    });

    testWidgets('renders the data builder for a successful payload',
        (tester) async {
      await tester.pumpWidget(_app(ResultStateView<List<int>>(
        result: Result.success(const [1, 2]),
        isEmpty: (data) => data.isEmpty,
        dataBuilder: (data) => Text('data ${data.length}'),
        emptyBuilder: () => const Text('empty'),
      )));

      expect(find.text('data 2'), findsOneWidget);
    });

    testWidgets('custom error builder replaces the default error widget',
        (tester) async {
      await tester.pumpWidget(_app(ResultStateView<int>(
        result: Result.failure('boom'),
        errorBuilder: (error) => Text('custom $error'),
        dataBuilder: (data) => Text('data $data'),
        emptyBuilder: () => const Text('empty'),
      )));

      expect(find.text('custom boom'), findsOneWidget);
      expect(find.byType(ErrorRetryWidget), findsNothing);
    });
  });

  testWidgets('a failed load is announced in place of the loading (#4165)', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    Widget view(Result<int>? result) => _app(
      ResultStateView<int>(
        result: result,
        dataBuilder: (data) => Text('data $data'),
        emptyBuilder: () => const Text('empty'),
        onRetry: () {},
      ),
    );
    List<String> live() => [
      for (final node in find.semantics.byFlag(SemanticsFlag.isLiveRegion).evaluate())
        node.label,
    ];
    await tester.pumpWidget(view(null));
    expect(live(), ['Loading...']);
    await tester.pumpWidget(view(Result.failure('offline')));
    await tester.pump();
    expect(live(), hasLength(1));
    expect(live().single, isNot('Loading...'));
    await tester.pumpWidget(view(Result.success(3)));
    await tester.pump();
    expect(live(), isEmpty);
    handle.dispose();
  });
}
