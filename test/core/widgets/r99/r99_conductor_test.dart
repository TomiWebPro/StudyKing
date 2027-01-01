import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_conductor.dart';

void main() {
  late BuildContext inside;
  final conducted = R99Conductor(
    child: Builder(
      builder: (context) {
        inside = context;
        return const SizedBox();
      },
    ),
  );

  testWidgets('everybody starts on the same beat', (tester) async {
    await tester.pumpWidget(conducted);
    final started = <String>[];
    R99Conductor.wait(inside, () => started.add('camera'));
    R99Conductor.wait(inside, () => started.add('page'));
    expect(started, isEmpty);
    await tester.pump();
    expect(started, ['camera', 'page']);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the beat waits for what must be there', (tester) async {
    await tester.pumpWidget(conducted);
    final film = Completer<void>();
    var started = false;
    R99Conductor.hold(inside, film.future);
    R99Conductor.wait(inside, () => started = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(started, isFalse);

    film.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(started, isTrue);
  });

  testWidgets('but not for long', (tester) async {
    await tester.pumpWidget(conducted);
    var started = false;
    R99Conductor.hold(inside, Completer<void>().future);
    R99Conductor.wait(inside, () => started = true);
    await tester.pump();
    await tester.pump(R99Conductor.patience ~/ 2);
    expect(started, isFalse);
    await tester.pump(R99Conductor.patience);
    expect(started, isTrue);
  });

  testWidgets('a finger is felt before it leaves again', (tester) async {
    await tester.pumpWidget(
      R99Conductor(
        child: Center(
          child: R99Touch(
            child: Builder(
              builder: (context) {
                inside = context;
                return const ColoredBox(
                  color: Colors.black,
                  child: SizedBox.square(dimension: 80),
                );
              },
            ),
          ),
        ),
      ),
    );
    final touch = R99Conductor.touchOf(inside)!;
    expect(touch.value, isFalse);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(R99Touch)),
    );
    expect(touch.value, isTrue);
    await finger.up();
    expect(touch.value, isFalse);

    final other = await tester.startGesture(
      tester.getCenter(find.byType(R99Touch)),
    );
    await other.cancel();
    expect(touch.value, isFalse);
  });

  testWidgets('without a conductor it starts after the frame', (tester) async {
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          inside = context;
          return const SizedBox();
        },
      ),
    );
    var started = false;
    R99Conductor.wait(inside, () => started = true);
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(started, isTrue);
  });
}
