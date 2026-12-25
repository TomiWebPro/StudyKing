import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/countdown.dart';

void main() {
  const whole = Duration(minutes: 10);

  test('tells what is left, as time and as a share', () {
    final time = Countdown();
    addTearDown(time.dispose);
    expect(time.value, isNull);
    expect(time.share, 0);

    time.run(const Duration(minutes: 4), whole: whole);
    expect(time.value, const Duration(minutes: 4));
    expect(time.share, closeTo(0.4, 1e-9));

    time.run(const Duration(seconds: -3), whole: whole);
    expect(time.value, Duration.zero, reason: 'a late tick is not a debt');
    expect(time.share, 0);
  });

  test('speaks up for a pause, although the time is the same', () {
    final time = Countdown();
    addTearDown(time.dispose);
    var calls = 0;
    time.addListener(() => calls++);

    time.run(const Duration(minutes: 4), whole: whole);
    time.run(const Duration(minutes: 4), whole: whole);
    expect(calls, 1, reason: 'nothing changed the second time');

    time.run(const Duration(minutes: 4), whole: whole, resting: true);
    expect(calls, 2);
    expect(time.resting, isTrue);

    time.stop();
    time.stop();
    expect(calls, 3);
    expect(time.value, isNull);
    expect(time.resting, isFalse);
  });
}
