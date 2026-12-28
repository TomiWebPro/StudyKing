import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/box_owner_registry.dart';

void main() {
  setUp(BoxOwnerRegistry.reset);
  tearDown(BoxOwnerRegistry.reset);

  test('reloads only the owners of the given boxes', () async {
    final reloaded = <String>[];
    BoxOwnerRegistry.register('box_a', Object(), () async => reloaded.add('a'));
    BoxOwnerRegistry.register('box_b', Object(), () async => reloaded.add('b'));

    await BoxOwnerRegistry.reloadFor(['box_a']);

    expect(reloaded, ['a']);
  });

  test('reloads an owner registered for several boxes only once', () async {
    var count = 0;
    final owner = Object();
    BoxOwnerRegistry.register('box_a', owner, () async => count++);
    BoxOwnerRegistry.register('box_b', owner, () async => count++);

    await BoxOwnerRegistry.reloadFor(['box_a', 'box_b']);

    expect(count, 1);
  });

  test('a failing owner is logged and does not stop the others', () async {
    final reloaded = <String>[];
    BoxOwnerRegistry.register(
      'box_a',
      Object(),
      () async => throw StateError('boom'),
    );
    BoxOwnerRegistry.register('box_a', Object(), () async => reloaded.add('ok'));

    await BoxOwnerRegistry.reloadFor(['box_a']);

    expect(reloaded, ['ok']);
  });

  test('unregister stops reloads for a disposed owner', () async {
    var count = 0;
    final owner = Object();
    BoxOwnerRegistry.register('box_a', owner, () async => count++);
    BoxOwnerRegistry.unregister('box_a', owner);

    await BoxOwnerRegistry.reloadFor(['box_a']);

    expect(count, 0);
    expect(BoxOwnerRegistry.registeredOwnerCount, 0);
  });
}
