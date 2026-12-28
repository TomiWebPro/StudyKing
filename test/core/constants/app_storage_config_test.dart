import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:studyking/core/constants/app_storage_config.dart';

void main() {
  group('StorageConfig', () {
    test('databaseName is studyking_v1.db', () {
      expect(StorageConfig.databaseName, 'studyking_v1.db');
    });

    test('hiveBoxName is studyking_storage_v1', () {
      expect(StorageConfig.hiveBoxName, 'studyking_storage_v1');
    });

    test('tempDirectoryName is temp', () {
      expect(StorageConfig.tempDirectoryName, 'temp');
    });

    test('cacheDirectoryName is cache', () {
      expect(StorageConfig.cacheDirectoryName, 'cache');
    });

    test('studyMaterialsDirectoryName is studyking', () {
      expect(StorageConfig.studyMaterialsDirectoryName, 'studyking');
    });

    test('sourcesDirectoryName is sources', () {
      expect(StorageConfig.sourcesDirectoryName, 'sources');
    });
  });

  group('StorageConfig async path methods', () {
    const channel = MethodChannel('plugins.flutter.io/path_provider');

    late Directory testDirectory;
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      testDirectory = await Directory.systemTemp.createTemp('studyking_storage_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
        switch (methodCall.method) {
          case 'getApplicationDocumentsDirectory':
            return p.join(testDirectory.path, 'docs');
          case 'getTemporaryDirectory':
            return p.join(testDirectory.path, 'temporary');
          case 'getApplicationCacheDirectory':
            return p.join(testDirectory.path, 'app_cache');
          default:
            return null;
        }
      });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await testDirectory.delete(recursive: true);
    });

    test('appStoragePath creates and returns studyking directory under documents',
        () async {
      final path = await StorageConfig.appStoragePath();
      expect(path, contains(p.join(testDirectory.path, 'docs')));
      expect(path, contains('studyking'));
    });

    test('tempDirectoryPath creates and returns temp directory', () async {
      final path = await StorageConfig.tempDirectoryPath();
      expect(path, contains(p.join(testDirectory.path, 'temporary')));
      expect(path, contains('temp'));
    });

    test('cacheDirectoryPath creates and returns cache directory', () async {
      final path = await StorageConfig.cacheDirectoryPath();
      expect(path, contains(p.join(testDirectory.path, 'app_cache')));
      expect(path, contains('cache'));
    });

    test('sourcesDirectoryPath creates sources under the documents storage',
        () async {
      final path = await StorageConfig.sourcesDirectoryPath();
      expect(path, contains(p.join(testDirectory.path, 'docs')));
      expect(path, endsWith(p.join('studyking', 'sources')));
      expect(await Directory(path).exists(), isTrue);
    });
  });
}
