import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/log_file_sink.dart';
import 'package:studyking/core/utils/logger.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('log_file_sink_test');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('LogFileSink', () {
    test('writes and reads back an entry', () {
      final sink = LogFileSink(directory: tempDir);

      final writeResult = sink.write('[W][Test] something failed');
      expect(writeResult.isSuccess, isTrue);

      final readResult = sink.readAll();
      expect(readResult.isSuccess, isTrue);
      expect(readResult.data, contains('[W][Test] something failed'));
    });

    test('entries survive a new sink instance (app restart)', () {
      LogFileSink(directory: tempDir).write('persisted before restart');

      final reopened = LogFileSink(directory: tempDir);
      expect(
        reopened.readAll().data!.join('\n'),
        contains('persisted before restart'),
      );
    });

    test('rotates to a single backup and stays bounded', () {
      final sink = LogFileSink(directory: tempDir, maxBytes: 100);

      for (var i = 0; i < 60; i++) {
        expect(sink.write('line $i').isSuccess, isTrue);
      }

      expect(sink.currentFile.lengthSync(), lessThanOrEqualTo(100));
      expect(sink.rotatedFile.existsSync(), isTrue);
      expect(
        sink.currentFile.lengthSync() + sink.rotatedFile.lengthSync(),
        lessThanOrEqualTo(2 * 100),
      );

      final entries = sink.readAll().data!;
      expect(entries.any((entry) => entry.contains('line 0')), isFalse,
          reason: 'oldest entries are dropped by rotation');
      expect(entries.any((entry) => entry.contains('line 59')), isTrue);
    });

    test('clear removes current and rotated entries', () {
      final sink = LogFileSink(directory: tempDir, maxBytes: 20);
      sink.write('entry that fills the file');
      sink.write('second entry rotates');

      expect(sink.clear().isSuccess, isTrue);
      expect(sink.readAll().data, isEmpty);
    });
  });

  group('Logger persistent sink', () {
    test('persists warn/error entries but not info/debug', () {
      final sink = LogFileSink(directory: tempDir);
      Logger.configurePersistentSink(sink);
      addTearDown(() => Logger.configurePersistentSink(null));

      const logger = Logger('SinkTest');
      logger.d('debug entry');
      logger.i('info entry');
      logger.w('warning entry');
      logger.e('error entry', StateError('boom'));

      final persisted = sink.readAll().data!.join('\n');
      expect(persisted, contains('warning entry'));
      expect(persisted, contains('error entry'));
      expect(persisted, contains('Error: Bad state: boom'));
      expect(persisted, isNot(contains('info entry')));
      expect(persisted, isNot(contains('debug entry')));
    });

    test('works without an installed sink', () {
      Logger.configurePersistentSink(null);

      const logger = Logger('NoSink');
      expect(() => logger.w('warning without sink'), returnsNormally);
      expect(() => logger.e('error without sink'), returnsNormally);
    });
  });
}
