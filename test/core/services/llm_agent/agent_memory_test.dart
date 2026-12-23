import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';

void main() {
  group('AgentMemoryStore', () {
    test('recallFact returns null for unknown key', () {
      final store = AgentMemoryStore();
      expect(store.recallFact('student-1', 'nonexistent'), isNull);
    });

    test('getSessionSummary returns null for unknown session', () {
      final store = AgentMemoryStore();
      expect(store.getSessionSummary('student-1', 'session-1'), isNull);
    });

    test('getSessionIds returns empty list for unknown student', () {
      final store = AgentMemoryStore();
      expect(store.getSessionIds('student-1'), isEmpty);
    });

    test('getStudentProfile returns null for unknown student', () {
      final store = AgentMemoryStore();
      expect(store.getStudentProfile('student-1'), isNull);
    });

    test('rememberFact before init fails loudly', () async {
      final store = AgentMemoryStore();
      final result =
          await store.rememberFact('student-1', 'preferred_style', 'visual');
      expect(result.isFailure, isTrue);
      // Nothing was persisted behind the caller's back.
      expect(store.recallFact('student-1', 'preferred_style'), isNull);
    });

    test('writes before init fail loudly instead of vanishing', () async {
      // Reproduces issue #384: writes used to be silent `_box?.put` no-ops.
      final store = AgentMemoryStore();
      expect(store.isInitialized, isFalse);

      final factResult =
          await store.rememberFact('student-1', 'key', 'value');
      expect(factResult.isFailure, isTrue);

      final summaryResult = await store.storeSessionSummary(
          'student-1', 'session-1', 'summary');
      expect(summaryResult.isFailure, isTrue);

      final profileResult =
          await store.storeStudentProfile('student-1', {'a': 1});
      expect(profileResult.isFailure, isTrue);

      final clearResult = await store.clearStudentMemory('student-1');
      expect(clearResult.isFailure, isTrue);

      // Nothing was persisted behind the caller's back.
      expect(store.recallFact('student-1', 'key'), isNull);
      expect(store.getSessionSummary('student-1', 'session-1'), isNull);
    });
  });

  group('AgentMemoryKeySchema', () {
    test('colliding segment pairs build distinct keys', () {
      expect(
        AgentMemoryKeySchema.fact('a', 'b_c'),
        isNot(equals(AgentMemoryKeySchema.fact('a_b', 'c'))),
      );
      expect(
        AgentMemoryKeySchema.sessionSummary('a', 'b_c'),
        isNot(equals(AgentMemoryKeySchema.sessionSummary('a_b', 'c'))),
      );
    });

    test('studentIdOf roundtrips ids containing separators', () {
      const ids = ['s1', 's10', 'a_b', r'a\b', '_leading', 'trailing_'];
      for (final id in ids) {
        expect(AgentMemoryKeySchema.studentIdOf(AgentMemoryKeySchema.fact(id, 'k')), id);
        expect(
          AgentMemoryKeySchema.studentIdOf(AgentMemoryKeySchema.sessionSummary(id, 's')),
          id,
        );
        expect(AgentMemoryKeySchema.studentIdOf(AgentMemoryKeySchema.sessionIndex(id)), id);
        expect(AgentMemoryKeySchema.studentIdOf(AgentMemoryKeySchema.profile(id)), id);
      }
    });

    test('belongsToStudent is exact, never substring', () {
      final s10Fact = AgentMemoryKeySchema.fact('s10', 'theme');
      expect(AgentMemoryKeySchema.belongsToStudent(s10Fact, 's1'), isFalse);
      expect(AgentMemoryKeySchema.belongsToStudent(s10Fact, 's10'), isTrue);
      expect(AgentMemoryKeySchema.belongsToStudent(s10Fact, ''), isFalse);
      expect(
        AgentMemoryKeySchema.belongsToStudent('unrelated_key', 's1'),
        isFalse,
      );
    });

    test('remapStudentId rewrites only the id segment', () {
      expect(
        AgentMemoryKeySchema.remapStudentId(
          AgentMemoryKeySchema.fact('old', 'theme'),
          previousId: 'old',
          currentId: 'new',
        ),
        AgentMemoryKeySchema.fact('new', 'theme'),
      );
      expect(
        AgentMemoryKeySchema.remapStudentId(
          AgentMemoryKeySchema.sessionSummary('old', 'session_1'),
          previousId: 'old',
          currentId: 'new',
        ),
        AgentMemoryKeySchema.sessionSummary('new', 'session_1'),
      );
      expect(
        AgentMemoryKeySchema.remapStudentId(
          AgentMemoryKeySchema.sessionIndex('old'),
          previousId: 'old',
          currentId: 'new',
        ),
        AgentMemoryKeySchema.sessionIndex('new'),
      );
      // Unknown shapes stay untouched.
      expect(
        AgentMemoryKeySchema.remapStudentId('other_key', previousId: 'old', currentId: 'new'),
        'other_key',
      );
    });
  });

  group('AgentMemoryStore session list encoding (Hive-backed)', () {
    late String hivePath;
    late AgentMemoryStore store;

    setUpAll(() {
      // Bootstrap-consistent: an isolated temp directory, never a shared or
      // application path (AGENTS.md / docs/development/testing.md).
      hivePath = Directory.systemTemp
          .createTempSync('agent_memory_test_$pid')
          .path;
      Hive.init(hivePath);
    });

    tearDownAll(() async {
      await Hive.close();
      if (hivePath.isNotEmpty) {
        await Directory(hivePath).delete(recursive: true);
      }
    });

    setUp(() async {
      final box = await Hive.openBox(HiveBoxNames.agentMemory);
      await box.clear();
      store = AgentMemoryStore();
      await store.init();
    });

    test('rememberFact and recallFact roundtrip through Hive', () async {
      final result =
          await store.rememberFact('student-1', 'preferred_style', 'visual');
      expect(result.isSuccess, isTrue);
      expect(store.recallFact('student-1', 'preferred_style'), equals('visual'));
    });

    test('sessionId containing commas roundtrips without splitting',
        () async {
      const sessionId = '2026-10-10,algebra,period-3';
      await store.storeSessionSummary('student-1', sessionId, 'summary text');

      final ids = store.getSessionIds('student-1');
      expect(ids, equals([sessionId]));
      expect(store.getSessionSummary('student-1', sessionId),
          equals('summary text'));
    });

    test('multiple sessionIds with commas are preserved distinctly',
        () async {
      const first = 'lesson,1';
      const second = 'lesson,2';
      await store.storeSessionSummary('student-1', first, 'first');
      await store.storeSessionSummary('student-1', second, 'second');

      expect(store.getSessionIds('student-1'), equals([first, second]));
      expect(store.getSessionSummary('student-1', first), equals('first'));
      expect(store.getSessionSummary('student-1', second), equals('second'));
    });

    test('duplicate sessionId is not stored twice', () async {
      const sessionId = 'session,with,commas';
      await store.storeSessionSummary('student-1', sessionId, 'first');
      await store.storeSessionSummary('student-1', sessionId, 'second');

      expect(store.getSessionIds('student-1'), equals([sessionId]));
    });

    test('legacy comma-joined session list is still readable', () async {
      final box = await Hive.openBox(HiveBoxNames.agentMemory);
      await box.put('agent_sessions_legacy-1', 'old-1,old-2');

      expect(store.getSessionIds('legacy-1'), equals(['old-1', 'old-2']));
    });

    test('session list is capped at 100 entries, oldest evicted', () async {
      for (var i = 0; i < 105; i++) {
        await store.storeSessionSummary('student-1', 'sess-$i', 'sum $i');
      }

      final ids = store.getSessionIds('student-1');
      expect(ids, hasLength(100));
      expect(ids.first, equals('sess-5'));
      expect(ids.last, equals('sess-104'));
    });

    test('concurrent summary stores keep both session ids', () async {
      // Reproduces #1927/#2139: the index is a read-modify-write across an
      // await, so overlapping stores used to clobber each other's id.
      final first = store.storeSessionSummary('student-1', 'sess-a', 'summary a');
      final second = store.storeSessionSummary('student-1', 'sess-b', 'summary b');
      final results = await Future.wait([first, second]);

      expect(results.every((result) => result.isSuccess), isTrue);
      expect(store.getSessionIds('student-1'), equals(['sess-a', 'sess-b']));
      expect(store.getSessionSummary('student-1', 'sess-a'), 'summary a');
      expect(store.getSessionSummary('student-1', 'sess-b'), 'summary b');
    });

    test('evicted session summary is deleted from the box', () async {
      // Reproduces #2403: the index dropped the id but the summary blob
      // stayed in the box forever, unreachable.
      for (var i = 0; i < 101; i++) {
        await store.storeSessionSummary('student-1', 'sess-$i', 'sum $i');
      }

      final box = await Hive.openBox(HiveBoxNames.agentMemory);
      expect(store.getSessionIds('student-1'), hasLength(100));
      expect(store.getSessionIds('student-1').first, 'sess-1');
      expect(box.get('agent_session_student-1_sess-0'), isNull);
      expect(store.getSessionSummary('student-1', 'sess-0'), isNull);
      expect(store.getSessionSummary('student-1', 'sess-1'), 'sum 1');
    });

    test('clearStudentMemory leaves other students intact', () async {
      // Reproduces #2431/#402: clearing s1 used to delete s10 by substring.
      await store.rememberFact('s1', 'theme', 'dark');
      await store.rememberFact('s10', 'theme', 'light');
      await store.storeStudentProfile('s1', {'grade': 'A'});
      await store.storeStudentProfile('s10', {'grade': 'B'});
      await store.storeSessionSummary('s1', 'sess-1', 'one');
      await store.storeSessionSummary('s10', 'sess-10', 'ten');

      final result = await store.clearStudentMemory('s1');

      expect(result.isSuccess, isTrue);
      expect(store.recallFact('s1', 'theme'), isNull);
      expect(store.recallFact('s10', 'theme'), 'light');
      expect(store.getStudentProfile('s1'), isNull);
      expect(store.getStudentProfile('s10'), {'grade': 'B'});
      expect(store.getSessionIds('s1'), isEmpty);
      expect(store.getSessionIds('s10'), ['sess-10']);
      expect(store.getSessionSummary('s1', 'sess-1'), isNull);
      expect(store.getSessionSummary('s10', 'sess-10'), 'ten');
    });

    test('empty student id clears nothing', () async {
      // Reproduces #2431/#402: an empty id matched every key and wiped the box.
      await store.rememberFact('s1', 'theme', 'dark');
      await store.storeSessionSummary('s1', 'sess-1', 'one');

      final result = await store.clearStudentMemory('');

      expect(result.isSuccess, isTrue);
      expect(store.recallFact('s1', 'theme'), 'dark');
      expect(store.getSessionIds('s1'), ['sess-1']);
      expect(store.getSessionSummary('s1', 'sess-1'), 'one');
    });

    test('colliding student/key segments are stored as distinct facts',
        () async {
      await store.rememberFact('a', 'b_c', 'first');
      await store.rememberFact('a_b', 'c', 'second');

      expect(store.recallFact('a', 'b_c'), 'first');
      expect(store.recallFact('a_b', 'c'), 'second');
      final box = await Hive.openBox(HiveBoxNames.agentMemory);
      final factKeys = box.keys
          .where((key) => key.toString().startsWith('agent_fact_'))
          .toList();
      expect(factKeys, hasLength(2));
    });

    group('profile-box migration (#1422)', () {
      test('skipped migration is retried on the next init', () async {
        final profileBox = await Hive.openBox(HiveBoxNames.profile);
        await profileBox.clear();
        await profileBox.put('agent_fact_retry-student_theme', 'dark');
        // The migration cannot run while the profile box is closed.
        await profileBox.close();

        final retryStore = AgentMemoryStore();
        await retryStore.init();

        final agentBox = await Hive.openBox(HiveBoxNames.agentMemory);
        expect(agentBox.get('agent_fact_retry-student_theme'), isNull,
            reason: 'nothing may migrate while the profile box is closed');

        // Next init with the profile box open must migrate the leftovers.
        final reopenedProfile = await Hive.openBox(HiveBoxNames.profile);
        await retryStore.init();

        expect(agentBox.get('agent_fact_retry-student_theme'), 'dark');
        expect(reopenedProfile.get('agent_fact_retry-student_theme'), isNull,
            reason: 'migrated keys are removed from the profile box');
      });

      test('migration never overwrites newer agent-box values', () async {
        final profileBox = await Hive.openBox(HiveBoxNames.profile);
        await profileBox.clear();
        final agentBox = await Hive.openBox(HiveBoxNames.agentMemory);
        await agentBox.put('agent_fact_s1_theme', 'newer');
        await profileBox.put('agent_fact_s1_theme', 'stale');
        await profileBox.put('agent_fact_s1_grade', 'A');

        final migrationStore = AgentMemoryStore();
        await migrationStore.init();

        expect(agentBox.get('agent_fact_s1_theme'), 'newer',
            reason: 'a stale profile-box value must not clobber the agent box');
        expect(agentBox.get('agent_fact_s1_grade'), 'A',
            reason: 'missing keys are still migrated');
        expect(profileBox.get('agent_fact_s1_theme'), isNull);
        expect(profileBox.get('agent_fact_s1_grade'), isNull);
      });
    });
  });
}
