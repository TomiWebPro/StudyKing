import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'hive_test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('setUpHive creates a temp dir that tearDownHive deletes', () async {
    final path = await HiveTestHelper.setUpHive();
    expect(Directory(path).existsSync(), isTrue);

    await HiveTestHelper.tearDownHive();

    expect(Directory(path).existsSync(), isFalse);
  });

  test('tearDownHive closes boxes opened through the harness', () async {
    await HiveTestHelper.setUpHive();
    final box = await HiveTestHelper.openTrackedBox<String>('harness_tracked');
    await box.put('key', 'value');
    expect(Hive.isBoxOpen('harness_tracked'), isTrue);

    await HiveTestHelper.tearDownHive();

    expect(Hive.isBoxOpen('harness_tracked'), isFalse);
  });

  test('tearDownHive closes boxes opened outside the harness', () async {
    await HiveTestHelper.setUpHive();
    await Hive.openBox<String>('harness_direct');
    expect(Hive.isBoxOpen('harness_direct'), isTrue);

    await HiveTestHelper.tearDownHive();

    expect(Hive.isBoxOpen('harness_direct'), isFalse);
  });

  test('cleanHive closes boxes and deletes the directory', () async {
    final path = await HiveTestHelper.initHive();
    await Hive.openBox<String>('harness_clean');
    expect(Hive.isBoxOpen('harness_clean'), isTrue);

    await HiveTestHelper.cleanHive(path);

    expect(Hive.isBoxOpen('harness_clean'), isFalse);
    expect(Directory(path).existsSync(), isFalse);
  });
}
