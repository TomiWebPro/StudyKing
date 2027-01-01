import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/app_messenger.dart';

Future<ScaffoldMessengerState> _pump(
  WidgetTester tester, {
  bool accessible = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(accessibleNavigation: accessible),
        child: AppMessenger(child: child!),
      ),
      home: const Scaffold(body: Text('page')),
    ),
  );
  return ScaffoldMessenger.of(tester.element(find.text('page')));
}

SnackBar _bar(String text) => SnackBar(
  content: Text(text),
  action: SnackBarAction(label: 'Open', onPressed: () {}),
);

void main() {
  testWidgets('a message with a button goes by itself', (tester) async {
    final messenger = await _pump(tester);
    messenger.showSnackBar(_bar('saved'));
    await tester.pumpAndSettle();
    expect(find.text('saved'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('saved'), findsNothing);
  });

  testWidgets('it can be closed at once', (tester) async {
    final messenger = await _pump(tester);
    messenger.showSnackBar(_bar('saved'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('saved'), findsNothing);
  });

  testWidgets('a newer message replaces the older one', (tester) async {
    final messenger = await _pump(tester);
    messenger.showSnackBar(_bar('first'));
    await tester.pumpAndSettle();
    messenger.showSnackBar(_bar('second'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
  });

  testWidgets('messages shown in one go follow each other', (tester) async {
    final messenger = await _pump(tester)
      ..showSnackBar(_bar('first'))
      ..showSnackBar(_bar('second'));
    await tester.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
    messenger.clearSnackBars();
    await tester.pumpAndSettle();
  });

  testWidgets('it waits for somebody who needs longer', (tester) async {
    final messenger = await _pump(tester, accessible: true);
    messenger.showSnackBar(_bar('saved'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('saved'), findsOneWidget);
  });
}
