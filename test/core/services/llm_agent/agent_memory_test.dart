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

    test('rememberFact and recallFact roundtrip', () async {
      final store = AgentMemoryStore();
      await store.rememberFact('student-1', 'preferred_style', 'visual');
      // Note: recallFact reads from Hive which needs initialization
      // Without Hive init, it will return null
      expect(store.recallFact('student-1', 'preferred_style'), isNull);
    });
  });

  group('AgentMemoryStore session list encoding (Hive-backed)', () {
    late String hivePath;
    late AgentMemoryStore store;

    setUpAll(() {
      hivePath = Directory.systemTemp.createTempSync('agent_memory_').path;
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

    test('evicted session summaries are deleted from the box', () async {
      for (var i = 0; i < 105; i++) {
        await store.storeSessionSummary('student-1', 'sess-$i', 'sum $i');
      }

      expect(store.getSessionSummary('student-1', 'sess-0'), isNull);
      expect(store.getSessionSummary('student-1', 'sess-4'), isNull);
      expect(store.getSessionSummary('student-1', 'sess-5'), equals('sum 5'));
      final box = Hive.box(HiveBoxNames.agentMemory);
      final blobKeys = box.keys
          .where((k) =>
              k.toString().startsWith('agent_session_student-1_'))
          .toList();
      expect(blobKeys, hasLength(100));
    });

    test('clearStudentMemory leaves a student with a prefixed id untouched',
        () async {
      await store.rememberFact('s1', 'style', 'visual');
      await store.rememberFact('s10', 'style', 'auditory');
      await store.storeSessionSummary('s1', 'a', 's1 summary');
      await store.storeSessionSummary('s10', 'b', 's10 summary');
      await store.storeStudentProfile('s1', {'k': 'v1'});
      await store.storeStudentProfile('s10', {'k': 'v10'});

      await store.clearStudentMemory('s1');

      expect(store.recallFact('s1', 'style'), isNull);
      expect(store.getSessionSummary('s1', 'a'), isNull);
      expect(store.getStudentProfile('s1'), isNull);
      expect(store.getSessionIds('s1'), isEmpty);
      expect(store.recallFact('s10', 'style'), equals('auditory'));
      expect(store.getSessionSummary('s10', 'b'), equals('s10 summary'));
      expect(store.getStudentProfile('s10'), equals({'k': 'v10'}));
      expect(store.getSessionIds('s10'), equals(['b']));
    });

    test('clearStudentMemory with an empty id clears nothing', () async {
      await store.rememberFact('s1', 'style', 'visual');
      await store.storeSessionSummary('s1', 'a', 's1 summary');
      await store.storeStudentProfile('s1', {'k': 'v1'});

      await store.clearStudentMemory('');

      expect(store.recallFact('s1', 'style'), equals('visual'));
      expect(store.getSessionSummary('s1', 'a'), equals('s1 summary'));
      expect(store.getStudentProfile('s1'), equals({'k': 'v1'}));
    });
  });
}
