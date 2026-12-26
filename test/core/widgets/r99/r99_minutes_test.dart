import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_minutes.dart';

void main() {
  late DateTime now;
  var built = 0;

  Widget app() => Directionality(
    textDirection: TextDirection.ltr,
    child: R99Minutes(
      clock: () => now,
      builder: (context, now) {
        built++;
        return Text('${now.hour}:${now.minute}');
      },
    ),
  );

  Future<void> pass(WidgetTester tester, Duration time) async {
    now = now.add(time);
    await tester.pump(time);
  }

  setUp(() {
    now = DateTime(2026, 12, 22, 23, 58, 40);
    built = 0;
  });

  testWidgets('builds when the minute is over, and not before', (tester) async {
    await tester.pumpWidget(app());
    expect(find.text('23:58'), findsOneWidget);

    await pass(tester, const Duration(seconds: 19));
    expect(built, 1);
    await pass(tester, const Duration(seconds: 1));
    expect(find.text('23:59'), findsOneWidget);
    await pass(tester, const Duration(seconds: 59));
    expect(built, 2);
    await pass(tester, const Duration(seconds: 1));
    expect(find.text('0:0'), findsOneWidget);
  });

  testWidgets('is right at once when the device wakes up', (tester) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await tester.pumpWidget(app());
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    now = DateTime(2026, 12, 23, 7, 30, 5);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(find.text('7:30'), findsOneWidget);

    await pass(tester, const Duration(seconds: 55));
    expect(find.text('7:31'), findsOneWidget);
  });
}
