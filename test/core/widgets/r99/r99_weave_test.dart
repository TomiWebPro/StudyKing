import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';

void main() {
  test('a thread is at least two pixels wide', () {
    expect(R99Weave.pitchAt(1), 2);
    expect(R99Weave.pitchAt(2), 3);
    expect(R99Weave.pitchAt(3), 5);
  });

  test('the cloth is plain until its weave is ready, and says when', () async {
    var told = 0;
    void tell() => told++;
    R99Weave.ready.addListener(tell);
    addTearDown(() => R99Weave.ready.removeListener(tell));
    expect(R99Weave.shader(2, Offset.zero), isNull);
    await R99Weave.load(2);
    expect(told, 1);
    expect(R99Weave.shader(2, Offset.zero), isNotNull);
    // It is made once.
    await R99Weave.load(2);
    expect(told, 1);
  });
}
