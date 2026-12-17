import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/utils/question_export_utils.dart';import 'package:studyking/core/utils/question_import_utils.dart';
import 'package:studyking/core/utils/string_extensions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QuestionImportUtils.importFromText', () {
    test('imports simple text lines as typedAnswer questions', () async {
      final result = await QuestionImportUtils.importFromText('Line 1\nLine 2\nLine 3');
      expect(result.isSuccess, true);
      final questions = result.data!;
      expect(questions.length, 3);
      expect(questions[0].text, 'Line 1');
      expect(questions[0].type, QuestionType.typedAnswer);
      expect(questions[1].text, 'Line 2');
      expect(questions[2].text, 'Line 3');
    });

    test('imports structured text with || delimiter', () async {
      final text = 'What is 2+2? || 4 || singleChoice || subj_math || topic_arithmetic';
      final result = await QuestionImportUtils.importFromText(text);
      expect(result.isSuccess, true);
      final questions = result.data!;
      expect(questions.length, 1);
      expect(questions[0].text, 'What is 2+2?');
      expect(questions[0].markscheme?.correctAnswer, '4');
      // No options segment exists in the text format, so the choice token is
      // converted to typedAnswer instead of an unanswerable empty choice
      // question (#2453).
      expect(questions[0].type, QuestionType.typedAnswer);
      expect(questions[0].subjectId, 'subj_math');
      expect(questions[0].topicId, 'topic_arithmetic');
    });

    test('choice type tokens without options import as typedAnswer (#2453)',
        () async {
      // A choice question with zero options can never be answered, so both
      // choice tokens must fall back to typedAnswer keeping the answer key.
      for (final token in ['singleChoice', 'multiChoice', 'sc', 'mc']) {
        final text = 'Pick all that apply || A, B || $token || subj_test || topic_test';
        final result = await QuestionImportUtils.importFromText(text);
        expect(result.isSuccess, true, reason: token);
        final questions = result.data!;
        expect(questions.length, 1, reason: token);
        expect(questions[0].type, QuestionType.typedAnswer, reason: token);
        expect(questions[0].markscheme?.correctAnswer, 'A, B', reason: token);
      }
    });

    test('imports structured text with typedAnswer type shorthand', () async {
      final text = 'Define x || x is a variable || ta || subj_math || topic_algebra';
      final result = await QuestionImportUtils.importFromText(text);
      expect(result.isSuccess, true);
      final questions = result.data!;
      expect(questions.length, 1);
      expect(questions[0].type, QuestionType.typedAnswer);
    });

    test('falls back to basic typedAnswer for lines without || delimiter', () async {
      final result = await QuestionImportUtils.importFromText('Just a plain line');
      expect(result.isSuccess, true);
      final questions = result.data!;
      expect(questions.length, 1);
      expect(questions[0].text, 'Just a plain line');
      expect(questions[0].type, QuestionType.typedAnswer);
      expect(questions[0].subjectId, '');
      expect(questions[0].topicId, '');
    });

    test('handles empty input', () async {
      final result = await QuestionImportUtils.importFromText('');
      expect(result.isSuccess, true);
      expect(result.data, isEmpty);
    });

    test('handles whitespace-only input', () async {
      final result = await QuestionImportUtils.importFromText('   \n  \n  ');
      expect(result.isSuccess, true);
      expect(result.data, isEmpty);
    });

    test('mixed structured and unstructured lines', () async {
      final text = 'Simple line\nWhat is 2+2? || 4 || singleChoice || subj_math || topic_arith\nAnother plain';
      final result = await QuestionImportUtils.importFromText(text);
      expect(result.isSuccess, true);
      final questions = result.data!;
      expect(questions.length, 3);
      expect(questions[0].type, QuestionType.typedAnswer);
      expect(questions[1].type, QuestionType.typedAnswer);
      expect(questions[1].markscheme?.correctAnswer, '4');
      expect(questions[2].type, QuestionType.typedAnswer);
    });

    test('generates unique IDs for each imported question', () async {
      final result = await QuestionImportUtils.importFromText('Q1\nQ2\nQ3');
      expect(result.isSuccess, true);
      final questions = result.data!;
      final ids = questions.map((q) => q.id).toSet();
      expect(ids.length, 3);
    });

    test('dedups duplicate text lines within a single text import (normalized)', () async {
      // The third line has different casing + surrounding whitespace but the
      // same normalized text as the first; the .normalized extension must
      // collapse them so the student never gets duplicate bank entries.
      final text = 'What is 2+2?\nWhat is 2+2?\n  what is 2+2?  \nDifferent question';
      final result = await QuestionImportUtils.importFromText(text);
      expect(result.isSuccess, true);
      final questions = result.data!;
      expect(questions.length, 2);
      expect(questions[0].text, 'What is 2+2?');
      expect(questions[1].text, 'Different question');
    });

    test('skips questions whose text already exists in the bank (existingTexts)', () async {
      // Text import assigns fresh random ids per line (see IdGenerator), so it
      // can never dedup by id. Bank-level dedup works on normalized text instead.
      final text = 'First question\nSecond question\nThird question';
      final firstResult = await QuestionImportUtils.importFromText(text);
      expect(firstResult.isSuccess, true);
      final existingTexts = firstResult.data!.map((q) => q.text.normalized).toSet();
      expect(existingTexts.length, 3);

      // Re-importing the same lines with those texts in the bank must skip all.
      final secondResult = await QuestionImportUtils.importFromText(
        text,
        existingTexts: existingTexts,
      );
      expect(secondResult.isSuccess, true);
      expect(secondResult.data, isEmpty);
    });

    test('preserves distinct questions while deduping text + within-batch', () async {
      final firstResult = await QuestionImportUtils.importFromText('Alpha\nBeta');
      expect(firstResult.isSuccess, true);
      final existingTexts = firstResult.data!.map((q) => q.text.normalized).toSet();

      final result = await QuestionImportUtils.importFromText(
        'Alpha\nBeta\nBeta\nGamma',
        existingTexts: existingTexts,
      );
      expect(result.isSuccess, true);
      // Alpha + Beta skipped by bank text match; one duplicate "Beta" skipped
      // within the batch; only Gamma remains.
      expect(result.data!.length, 1);
      expect(result.data!.first.text, 'Gamma');
    });
  });

  group('QuestionImportUtils.importFromJsonString', () {
    test('imports valid JSON string', () async {
      final json = '''
      [
        {
          "id": "q1",
          "text": "Test question",
          "type": 0,
          "difficulty": 1,
          "subjectId": "subj_1",
          "topicId": "topic_1",
          "options": [],
          "createdAt": "2026-01-01T00:00:00.000",
          "updatedAt": "2026-01-01T00:00:00.000"
        }
      ]
      ''';
      final result = await QuestionImportUtils.importFromJsonString(json);
      expect(result.isSuccess, true);
      expect(result.data!.length, 1);
      expect(result.data![0].text, 'Test question');
      expect(result.data![0].id, 'q1');
    });

    test('skips existing IDs with skipExisting strategy', () async {
      final json = '''
      [
        {"id": "q1", "text": "First", "type": 0, "difficulty": 1, "subjectId": "", "topicId": "", "options": [], "createdAt": "2026-01-01T00:00:00.000", "updatedAt": "2026-01-01T00:00:00.000"},
        {"id": "q2", "text": "Second", "type": 0, "difficulty": 1, "subjectId": "", "topicId": "", "options": [], "createdAt": "2026-01-01T00:00:00.000", "updatedAt": "2026-01-01T00:00:00.000"}
      ]
      ''';
      final result = await QuestionImportUtils.importFromJsonString(
        json,
        existingIds: {'q1'},
        strategy: ConflictStrategy.skipExisting,
      );
      expect(result.isSuccess, true);
      expect(result.data!.length, 1);
      expect(result.data![0].id, 'q2');
    });

    test('handles empty JSON array', () async {
      final result = await QuestionImportUtils.importFromJsonString('[]');
      expect(result.isSuccess, true);
      expect(result.data, isEmpty);
    });

    test('dedups duplicate ids within one JSON string (#2457)', () async {
      final json = '''
      [
        {"id": "q_dup", "text": "First", "type": 0, "difficulty": 1, "subjectId": "", "topicId": "", "options": [], "createdAt": "2026-01-01T00:00:00.000", "updatedAt": "2026-01-01T00:00:00.000"},
        {"id": "q_dup", "text": "Second", "type": 0, "difficulty": 1, "subjectId": "", "topicId": "", "options": [], "createdAt": "2026-01-01T00:00:00.000", "updatedAt": "2026-01-01T00:00:00.000"},
        {"id": "q_other", "text": "Other", "type": 0, "difficulty": 1, "subjectId": "", "topicId": "", "options": [], "createdAt": "2026-01-01T00:00:00.000", "updatedAt": "2026-01-01T00:00:00.000"}
      ]
      ''';
      final result = await QuestionImportUtils.importFromJsonString(json);
      expect(result.isSuccess, true);
      expect(result.data!.length, 2);
      expect(result.data!.map((q) => q.id), ['q_dup', 'q_other']);
      expect(result.data!.first.text, 'First');
    });

    test('rejects invalid JSON', () async {
      final result = await QuestionImportUtils.importFromJsonString('not json');
      expect(result.isSuccess, false);
    });

    test('parses tags and allowedAnswerTypes from JSON', () async {
      final json = '''
      [
        {
          "id": "q_tags",
          "text": "Tagged question",
          "type": 0,
          "difficulty": 1,
          "subjectId": "subj_1",
          "topicId": "topic_1",
          "options": [],
          "tags": ["tag1", "tag2"],
          "allowedAnswerTypes": "text,voice",
          "difficultyText": "hard",
          "createdAt": "2026-01-01T00:00:00.000",
          "updatedAt": "2026-01-01T00:00:00.000"
        }
      ]
      ''';
      final result = await QuestionImportUtils.importFromJsonString(json);
      expect(result.isSuccess, true);
      final q = result.data!.first;
      expect(q.tags, ['tag1', 'tag2']);
      expect(q.allowedAnswerTypes, 'text,voice');
      expect(q.difficultyText, 'hard');
    });

    test(
        'round-trips an exported question preserving id, markscheme, '
        'nextReview and validationStatus (#2396)', () async {
      final nextReview = DateTime(2026, 7, 1);
      final original = Question(
        id: 'q_roundtrip',
        text: 'Round trip me',
        type: QuestionType.typedAnswer,
        difficulty: 2,
        subjectId: 'subj_1',
        topicId: 'topic_1',
        options: const ['A', 'B'],
        markscheme: Markscheme(correctAnswer: 'A', acceptableAnswers: ['B']),
        nextReview: nextReview,
        validationStatus: ValidationStatus.approved,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 2),
      );

      // Same payload shape as QuestionExportUtils.exportAsJson.
      final json = jsonEncode([original.toJson()]);
      final result = await QuestionImportUtils.importFromJsonString(json);

      expect(result.isSuccess, true);
      final restored = result.data!.single;
      expect(restored.id, original.id);
      expect(restored.text, original.text);
      expect(restored.markscheme?.correctAnswer, 'A');
      expect(restored.markscheme?.acceptableAnswers, ['B']);
      expect(restored.nextReview, nextReview);
      expect(restored.validationStatus, ValidationStatus.approved);
    });

    test('honours the overwrite conflict strategy', () async {
      final json = '''
      [
        {"id": "q1", "text": "Updated first", "type": 0, "difficulty": 1, "subjectId": "", "topicId": "", "options": [], "createdAt": "2026-01-01T00:00:00.000", "updatedAt": "2026-01-01T00:00:00.000"},
        {"id": "q2", "text": "Second", "type": 0, "difficulty": 1, "subjectId": "", "topicId": "", "options": [], "createdAt": "2026-01-01T00:00:00.000", "updatedAt": "2026-01-01T00:00:00.000"}
      ]
      ''';
      final result = await QuestionImportUtils.importFromJsonString(
        json,
        existingIds: {'q1'},
        strategy: ConflictStrategy.overwrite,
      );
      expect(result.isSuccess, true);
      expect(result.data!.map((q) => q.id), ['q1', 'q2']);
      expect(result.data!.first.text, 'Updated first');
    });

    test('accepts a single question object as a backup payload', () async {
      final json = '{"id": "q_single", "text": "Solo", "type": 0, '
          '"difficulty": 1, "subjectId": "", "topicId": "", "options": [], '
          '"createdAt": "2026-01-01T00:00:00.000", '
          '"updatedAt": "2026-01-01T00:00:00.000"}';
      final result = await QuestionImportUtils.importFromJsonString(json);
      expect(result.isSuccess, true);
      expect(result.data!.single.id, 'q_single');
    });
  });

  group('QuestionImportUtils.importFromCsv', () {
    test('keeps multi-line cells from its own export in one row (#3833)',
        () async {
      final now = DateTime(2026, 1, 1);
      final question = Question(
        id: 'q_multi',
        text: 'Line one\nLine two, with a "quote"',
        type: QuestionType.singleChoice,
        subjectId: 's',
        topicId: 't',
        explanation: 'Because\r\nreasons',
        createdAt: now,
        updatedAt: now,
      );
      final file = File('${Directory.systemTemp.path}/multi_line_'
          '${DateTime.now().microsecondsSinceEpoch}.csv');
      addTearDown(() => file.delete());
      await file.writeAsString(QuestionExportUtils.buildCsv([question]));

      final report = (await QuestionImportUtils.importFromCsv(file.path)).data!;

      expect(report.malformedCount, 0);
      expect(report.questions.single.text, question.text);
      expect(report.questions.single.explanation, question.explanation);
    });

    test('imports from CSV file with 18-column format', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt
 q_imp_1,Imported question,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Explanation text,tag1;tag2,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000''';
      final file = File('${Directory.systemTemp.path}/test_import_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      final report = result.data!;
      expect(report.questions.length, 1);
      expect(report.questions[0].text, 'Imported question');
      expect(report.questions[0].subjectId, 'subj_1');
      expect(report.questions[0].topicId, 'topic_1');
      expect(report.questions[0].options, ['opt1', 'opt2']);
      expect(report.questions[0].allowedAnswerTypes, 'text');
      expect(report.questions[0].markscheme?.correctAnswer, 'opt1');
      expect(report.questions[0].explanation, 'Explanation text');
      expect(report.questions[0].tags, ['tag1', 'tag2']);
      expect(report.questions[0].difficultyText, 'easy');
      expect(report.questions[0].nextReview, DateTime(2026, 6, 1));
      expect(report.questions[0].srDataJson, isNull);
      expect(report.malformedCount, 0);
      expect(report.skippedRows, isEmpty);

      await file.delete();
    });

    test('roundtrips srDataJson and nextReview through CSV export/import', () async {
      const srDataJson =
          '{"repetitions":3,"easeFactor":2.36,"interval":11,'
          '"previousInterval":6,"lastReview":"2026-05-01T00:00:00.000",'
          '"log":[{"interval":11,"grade":4}]}';
      final question = Question(
        id: 'q_rt_1',
        text: 'Roundtrip, with "quotes" and, commas',
        type: QuestionType.singleChoice,
        subjectId: 'subj_1',
        topicId: 'topic_1',
        options: ['A', 'B'],
        markscheme: Markscheme(correctAnswer: 'A'),
        // UTC so the assertion is timezone-independent: master exports
        // timestamps as explicit UTC (Z) and DateTime.parse returns UTC.
        nextReview: DateTime.utc(2026, 6, 1),
        srDataJson: srDataJson,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 5, 20),
      );
      final csv = QuestionExportUtils.buildCsv([question]);
      final path =
          '${Directory.systemTemp.path}/test_import_roundtrip_${DateTime.now().millisecondsSinceEpoch}.csv';
      final file = File(path);
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      final imported = result.data!.questions.single;
      expect(imported.srDataJson, srDataJson);
      expect(imported.nextReview, DateTime.utc(2026, 6, 1));

      await file.delete();
    });

    test('19-column row with empty srDataJson keeps nextReview', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt,srDataJson
 q_empty_sr,Empty sr data,0,1,subj_1,topic_1,,src_1,opt1,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000,''';
      final file = File(
          '${Directory.systemTemp.path}/test_import_empty_sr_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      final imported = result.data!.questions.single;
      expect(imported.srDataJson, isNull);
      expect(imported.nextReview, DateTime(2026, 6, 1));

      await file.delete();
    });

    test('invalid srDataJson drops both srDataJson and nextReview', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt,srDataJson
 q_bad_sr,Invalid sr data,0,1,subj_1,topic_1,,src_1,opt1,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000,not-json{
 q_arr_sr,Array sr data,0,1,subj_1,topic_1,,src_1,opt1,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000,"[1,2]"''';
      final file = File(
          '${Directory.systemTemp.path}/test_import_bad_sr_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      final report = result.data!;
      expect(report.questions.length, 2);
      expect(report.malformedCount, 0);
      for (final imported in report.questions) {
        expect(imported.srDataJson, isNull);
        expect(imported.nextReview, isNull);
      }

      await file.delete();
    });

    test('imports from old CSV with 13-column format (backward compat)', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,sourceIds,options,correctAnswer,explanation,model,createdAt,updatedAt
 q_old,Old question,0,1,subj_1,topic_1,src_1,opt1|opt2,opt1,Old explanation,,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000''';
      final file = File('${Directory.systemTemp.path}/test_import_old_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      final report = result.data!;
      expect(report.questions.length, 1);
      expect(report.questions[0].text, 'Old question');
      expect(report.questions[0].subjectId, 'subj_1');
      expect(report.questions[0].topicId, 'topic_1');
      expect(report.questions[0].sourceIds, ['src_1']);
      expect(report.questions[0].options, ['opt1', 'opt2']);
      expect(report.questions[0].markscheme?.correctAnswer, 'opt1');
      expect(report.questions[0].explanation, 'Old explanation');

      await file.delete();
    });

    test('importFromCsv fails on missing file', () async {
      final result = await QuestionImportUtils.importFromCsv('/nonexistent/file.csv');
      expect(result.isSuccess, false);
    });

    test('logs and reports malformed CSV row instead of silently dropping', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt
 q_valid,Valid question,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Explanation,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000
MALFORMED_ROW_WITH_TOO_FEW_COLUMNS
q_valid2,Another valid,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000''';
      final file = File('${Directory.systemTemp.path}/test_import_malformed_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final records = <String>[];
      final originalPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => records.add(message ?? '');

      final result = await QuestionImportUtils.importFromCsv(file.path);

      debugPrint = originalPrint;
      await file.delete();

      expect(result.isSuccess, true);
      final report = result.data!;
      expect(report.questions.length, 2);
      expect(report.malformedCount, 1);
      expect(report.skippedRows.length, 1);
      expect(report.skippedRows.first, contains('MALFORMED_ROW_WITH_TOO_FEW_COLUMNS'));
      expect(report.totalSkipped, 1);
      // Verify malformed row was logged via _logger.w
      expect(
        records.any((r) => r.contains('Failed to parse question CSV row')),
        isTrue,
        reason: 'expected _logger.w for malformed CSV row',
      );
      // Verify summary log includes malformed count
      expect(
        records.any((r) => r.contains('malformed')),
        isTrue,
        reason: 'expected summary log with malformed count',
      );
    });

    test('reports multiple malformed rows with skippedRows list', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt
q_good,Good question,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000
bad1,only_two
bad2,also_bad
q_good2,Second good,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000''';
      final file = File('${Directory.systemTemp.path}/test_import_multi_malformed_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      final report = result.data!;
      expect(report.questions.length, 2);
      expect(report.malformedCount, 2);
      expect(report.skippedRows, contains('bad1,only_two'));
      expect(report.skippedRows, contains('bad2,also_bad'));

      await file.delete();
    });

    test('empty file with only header returns empty report', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt''';
      final file = File('${Directory.systemTemp.path}/test_import_empty_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      expect(result.data!.questions, isEmpty);
      expect(result.data!.malformedCount, 0);

      await file.delete();
    });

    test('skips existing IDs when existingIds provided (skipExisting)', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt
q_keep,Keep this,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Explanation,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000
q_dup,Import duplicate,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000''';
      final file = File('${Directory.systemTemp.path}/test_import_existing_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(
        file.path,
        existingIds: {'q_dup'},
      );
      expect(result.isSuccess, true);
      final report = result.data!;
      expect(report.questions.length, 1);
      expect(report.questions[0].id, 'q_keep');
      expect(report.skippedDueToConflict, 1);

      await file.delete();
    });

    test('duplicate ids within one CSV file yield one question and one skip (#2457)', () async {
      final csv = '''id,text,type,difficulty,subjectId,topicId,variantIds,sourceIds,options,allowedAnswerTypes,correctAnswer,explanation,tags,model,difficultyText,nextReview,createdAt,updatedAt
q_dup_in_file,First version,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000
q_dup_in_file,Second version,0,1,subj_1,topic_1,,src_1,opt1|opt2,text,opt1,Exp,tag1,,easy,2026-06-01T00:00:00.000,2026-01-01T00:00:00.000,2026-05-20T00:00:00.000''';
      final file = File('${Directory.systemTemp.path}/test_import_dup_ids_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(csv);

      final result = await QuestionImportUtils.importFromCsv(file.path);
      expect(result.isSuccess, true);
      final report = result.data!;
      expect(report.questions.length, 1);
      expect(report.questions.single.text, 'First version');
      expect(report.skippedDueToConflict, 1);

      await file.delete();
    });
  });

  group('QuestionImportUtils.importFromJson', () {
    test('import from JSON file', () async {
      final json = '''
      [
        {
          "id": "q_file_1",
          "text": "From file",
          "type": 1,
          "difficulty": 2,
          "subjectId": "subj_2",
          "topicId": "",
          "options": ["A", "B"],
          "createdAt": "2026-01-01T00:00:00.000",
          "updatedAt": "2026-01-01T00:00:00.000"
        }
      ]
      ''';
      final file = File('${Directory.systemTemp.path}/test_import_json_${DateTime.now().millisecondsSinceEpoch}.json');
      await file.writeAsString(json);

      final result = await QuestionImportUtils.importFromJson(file.path);
      expect(result.isSuccess, true);
      expect(result.data!.length, 1);
      expect(result.data![0].text, 'From file');
      expect(result.data![0].type, QuestionType.values[1]);

      await file.delete();
    });
  });
}
