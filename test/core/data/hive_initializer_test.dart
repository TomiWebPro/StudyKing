import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_initializer.dart';

import '../../helpers/hive_test_utils.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await HiveTestHelper.setUpHive();
    await HiveInitializer.initialize();
  });

  tearDownAll(() async {
    // Closes every box opened by HiveInitializer.initialize() and deletes
    // the temporary Hive directory.
    await HiveTestHelper.tearDownHive();
  });

  group('HiveInitializer', () {
    test('initialize opens all expected boxes', () {
      expect(Hive.isBoxOpen('question_evaluations'), isTrue);
      expect(Hive.isBoxOpen('mastery_states'), isTrue);
      expect(Hive.isBoxOpen('question_mastery_states'), isTrue);
      expect(Hive.isBoxOpen('topic_dependencies'), isTrue);
      expect(Hive.isBoxOpen('learning_plans'), isTrue);
      expect(Hive.isBoxOpen('subjects'), isTrue);
      expect(Hive.isBoxOpen('topics'), isTrue);
      expect(Hive.isBoxOpen('questions'), isTrue);
      expect(Hive.isBoxOpen('answers'), isTrue);
      expect(Hive.isBoxOpen('sources'), isTrue);
      expect(Hive.isBoxOpen('attempts'), isTrue);
      expect(Hive.isBoxOpen('lessons'), isTrue);
      expect(Hive.isBoxOpen('sessions'), isTrue);
      expect(Hive.isBoxOpen('progress'), isTrue);
      expect(Hive.isBoxOpen('tasks'), isTrue);
      expect(Hive.isBoxOpen('conversations'), isTrue);
      expect(Hive.isBoxOpen('tutor_sessions'), isTrue);
      expect(Hive.isBoxOpen('plan_adherence_metrics'), isTrue);
      expect(Hive.isBoxOpen('mastery_improvement_metrics'), isTrue);
    });

    test('initialize registers adapters', () {
      expect(Hive.isAdapterRegistered(24), isTrue);
      expect(Hive.isAdapterRegistered(14), isTrue);
      expect(Hive.isAdapterRegistered(16), isTrue);
      expect(Hive.isAdapterRegistered(17), isTrue);
      expect(Hive.isAdapterRegistered(18), isTrue);
      expect(Hive.isAdapterRegistered(19), isTrue);
      expect(Hive.isAdapterRegistered(12), isTrue);
      expect(Hive.isAdapterRegistered(27), isTrue);
      expect(Hive.isAdapterRegistered(28), isTrue);
      expect(Hive.isAdapterRegistered(30), isTrue);
      expect(Hive.isAdapterRegistered(31), isTrue);
    });

    test('can re-initialize without error when adapters already registered', () async {
      await expectLater(HiveInitializer.initialize(), completes);
    });
  });
}
