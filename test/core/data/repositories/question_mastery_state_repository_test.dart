import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/features/practice/data/adapters/question_mastery_state_adapter.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';

class _FakeQuestionMasteryStateBox implements Box<QuestionMasteryState> {
  final Map<String, QuestionMasteryState> _storage = {};
  bool failWrites = false;

  @override
  Iterable<QuestionMasteryState> get values => _storage.values;

  @override
  QuestionMasteryState? get(dynamic key, {QuestionMasteryState? defaultValue}) =>
      _storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, QuestionMasteryState value) async {
    if (failWrites) throw StateError('disk full');
    _storage[key.toString()] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _storage.remove(key.toString());
  }

  @override
  Future<int> clear() async {
    final count = _storage.length;
    _storage.clear();
    return count;
  }

  @override
  int get length => _storage.length;

  @override
  bool get isOpen => true;

  @override
  String get name => 'questionMasteryStates';

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key.toString());

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

QuestionMasteryState _createQS({
  String studentId = 's1',
  String questionId = 'q1',
  DateTime? nextReview,
  double masteryLevel = 0.5,
}) {
  return QuestionMasteryState(
    studentId: studentId,
    questionId: questionId,
    lastAttempt: DateTime(2026, 5, 12),
    nextReview: nextReview,
    masteryLevel: masteryLevel,
  );
}

void main() {
  group('QuestionMasteryStateRepository', () {
    late _FakeQuestionMasteryStateBox box;
    late QuestionMasteryStateRepository repository;

    setUp(() {
      box = _FakeQuestionMasteryStateBox();
      repository = QuestionMasteryStateRepository()..attachBox(box);
    });

    group('getQuestionMasteryState', () {
      test('returns existing state when found', () async {
        final state = _createQS();
        await box.put('s1_q1', state);

        final result = await repository.getQuestionMasteryState('s1', 'q1');
        expect(result.isSuccess, isTrue);
        expect(result.data?.questionId, 'q1');
      });

      test('creates initial state when not found', () async {
        final result = await repository.getQuestionMasteryState('s1', 'q1');
        expect(result.isSuccess, isTrue);
        expect(result.data?.studentId, 's1');
        expect(result.data?.questionId, 'q1');
        expect(result.data?.correctCount, 0);
      });

      test('a miss returns an initial state without writing to the box',
          () async {
        final result = await repository.getQuestionMasteryState('s1', 'q1');
        expect(result.isSuccess, isTrue);
        expect(box.length, 0);
      });

      test('a miss is not immediately counted as due', () async {
        await repository.getQuestionMasteryState('s1', 'q1');

        final due = await repository.getDueQuestions('s1',
            asOf: DateTime(2026, 5, 12));

        expect(due.data, isEmpty);
      });

      test('a concurrent update between read and return is not lost',
          () async {
        final read = repository.getQuestionMasteryState('s1', 'q1');
        // Runs while the getter is suspended at its first await.
        await repository.updateQuestionMasteryState(
          _createQS(masteryLevel: 0.9),
        );

        final readResult = await read;
        expect(readResult.isSuccess, isTrue);
        expect(box.get('s1_q1')!.masteryLevel, 0.9);
        final reloaded =
            await repository.getQuestionMasteryState('s1', 'q1');
        expect(reloaded.data?.masteryLevel, 0.9);
      });

      test('returns distinct states for different pairs', () async {
        final result1 = await repository.getQuestionMasteryState('s1', 'q1');
        final result2 = await repository.getQuestionMasteryState('s2', 'q2');

        expect(result1.data?.studentId, 's1');
        expect(result1.data?.questionId, 'q1');
        expect(result2.data?.studentId, 's2');
        expect(result2.data?.questionId, 'q2');
      });
    });

    group('updateQuestionMasteryState', () {
      test('saves and retrieves updated state', () async {
        final state = _createQS(masteryLevel: 0.8);
        await repository.updateQuestionMasteryState(state);

        final result = await repository.getQuestionMasteryState('s1', 'q1');
        expect(result.data?.masteryLevel, 0.8);
      });

      test('overwrites existing state', () async {
        final state1 = _createQS(masteryLevel: 0.3);
        await repository.updateQuestionMasteryState(state1);

        final state2 = _createQS(masteryLevel: 0.9);
        await repository.updateQuestionMasteryState(state2);

        final result = await repository.getQuestionMasteryState('s1', 'q1');
        expect(result.data?.masteryLevel, 0.9);
      });

      test('surfaces a failed write as a Result failure', () async {
        box.failWrites = true;

        final result =
            await repository.updateQuestionMasteryState(_createQS());

        expect(result.isFailure, isTrue);
        expect(result.error, contains('disk full'));
      });
    });

    group('getDueQuestions', () {
      test('returns questions with past nextReview', () async {
        await box.put('s1_q1', _createQS(
          questionId: 'q1', nextReview: DateTime(2020, 1, 1)));
        await box.put('s1_q2', _createQS(
          questionId: 'q2', nextReview: DateTime(2099, 1, 1)));

        final result = await repository.getDueQuestions('s1',
            asOf: DateTime(2026, 5, 12));
        expect(result.isSuccess, isTrue);
        expect(result.data?.length, 1);
        expect(result.data![0].questionId, 'q1');
      });

      test('returns empty when none due', () async {
        await box.put('s1_q1', _createQS(
          questionId: 'q1', nextReview: DateTime(2099, 1, 1)));

        final result = await repository.getDueQuestions('s1',
            asOf: DateTime(2026, 5, 12));
        expect(result.data, isEmpty);
      });

      test('excludes other students questions', () async {
        await box.put('s1_q1', _createQS(
          questionId: 'q1', nextReview: DateTime(2020, 1, 1)));
        await box.put('s2_q2', _createQS(
          studentId: 's2', questionId: 'q2',
          nextReview: DateTime(2020, 1, 1)));

        final result = await repository.getDueQuestions('s1',
            asOf: DateTime(2026, 5, 12));
        expect(result.data?.length, 1);
      });

      test('sorts due questions by nextReview ascending', () async {
        await box.put('s1_q1', _createQS(
          questionId: 'q1', nextReview: DateTime(2020, 6, 1)));
        await box.put('s1_q2', _createQS(
          questionId: 'q2', nextReview: DateTime(2020, 1, 1)));

        final result = await repository.getDueQuestions('s1',
            asOf: DateTime(2026, 5, 12));
        expect(result.data![0].questionId, 'q2');
        expect(result.data![1].questionId, 'q1');
      });
    });

    group('getAtRiskQuestions', () {
      test('returns questions below mastery threshold', () async {
        await box.put('s1_q1', _createQS(questionId: 'q1', masteryLevel: 0.3));
        await box.put('s1_q2', _createQS(questionId: 'q2', masteryLevel: 0.7));
        await box.put('s1_q3', _createQS(questionId: 'q3', masteryLevel: 0.4));

        final result = await repository.getAtRiskQuestions('s1');
        expect(result.data?.length, 2);
      });

      test('returns empty when all above threshold', () async {
        await box.put('s1_q1', _createQS(questionId: 'q1', masteryLevel: 0.7));
        await box.put('s1_q2', _createQS(questionId: 'q2', masteryLevel: 0.9));

        final result = await repository.getAtRiskQuestions('s1');
        expect(result.data, isEmpty);
      });

      test('sorts by masteryLevel ascending', () async {
        await box.put('s1_q1', _createQS(questionId: 'q1', masteryLevel: 0.4));
        await box.put('s1_q2', _createQS(questionId: 'q2', masteryLevel: 0.1));
        await box.put('s1_q3', _createQS(questionId: 'q3', masteryLevel: 0.3));

        final result = await repository.getAtRiskQuestions('s1');
        expect(result.data![0].masteryLevel, 0.1);
        expect(result.data![1].masteryLevel, 0.3);
        expect(result.data![2].masteryLevel, 0.4);
      });

      test('uses custom threshold', () async {
        await box.put('s1_q1', _createQS(questionId: 'q1', masteryLevel: 0.6));
        await box.put('s1_q2', _createQS(questionId: 'q2', masteryLevel: 0.8));

        final result = await repository.getAtRiskQuestions('s1', threshold: 0.7);
        expect(result.data?.length, 1);
        expect(result.data![0].questionId, 'q1');
      });
    });
  });

  group('QuestionMasteryStateRepository (init with real Hive)', () {
    late QuestionMasteryStateRepository repository;
    late String hivePath;

    setUpAll(() {
      Hive.registerAdapter(QuestionMasteryStateAdapter());
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('qms_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      repository = QuestionMasteryStateRepository();
      await repository.init();
    });

    tearDown(() async {
      await Hive.box<QuestionMasteryState>('question_mastery_states').close();
      await Hive.deleteBoxFromDisk('question_mastery_states');
    });

    test('init opens box and supports CRUD', () async {
      final state = QuestionMasteryState.initial(studentId: 's1', questionId: 'q1', now: DateTime.now());
      await repository.updateQuestionMasteryState(state);
      final result = await repository.getQuestionMasteryState('s1', 'q1');
      expect(result.isSuccess, isTrue);
      expect(result.data?.questionId, 'q1');
    });

    test('a miss on a real box leaves it empty', () async {
      final result = await repository.getQuestionMasteryState('s1', 'q1');
      expect(result.isSuccess, isTrue);
      expect(repository.box.isEmpty, isTrue);
    });

    test('getDueQuestions works after init', () async {
      await repository.updateQuestionMasteryState(QuestionMasteryState.initial(studentId: 's1', questionId: 'q1', now: DateTime(2020, 1, 1)));
      await repository.updateQuestionMasteryState(QuestionMasteryState.initial(studentId: 's1', questionId: 'q2', now: DateTime.now()));
      final result = await repository.getDueQuestions('s1', asOf: DateTime(2026, 5, 12));
      expect(result.data?.length, 1);
      expect(result.data![0].questionId, 'q1');
    });

    test('getAtRiskQuestions works after init', () async {
      await repository.updateQuestionMasteryState(_createQS(questionId: 'q1', masteryLevel: 0.3));
      await repository.updateQuestionMasteryState(_createQS(questionId: 'q2', masteryLevel: 0.8));
      final result = await repository.getAtRiskQuestions('s1');
      expect(result.data?.length, 1);
      expect(result.data![0].questionId, 'q1');
    });
  });
}
