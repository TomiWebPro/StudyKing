import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/ingestion/services/question_bank_csv_parser.dart';

void main() {
  group('QuestionBankCsvParser.parse round-trip', () {
    test('parses singleChoice, multiChoice and typedAnswer rows', () {
      const csv = 'text,type,options,correctAnswer,explanation,topic,difficulty\n'
          '"What is 2+2?",singleChoice,"3|4|5",4,"2+2 equals 4.",Algebra,1\n'
          '"Select primes",multiChoice,"2|3|4|5","2|3|5","2, 3 and 5 are prime.",Algebra,2\n'
          '"What is photosynthesis?",typedAnswer,,"Converts light to energy","Plants convert light.",Biology,1';

      final result = QuestionBankCsvParser.parse(csv);

      expect(result.isSuccess, isTrue);
      final questions = result.data!;
      expect(questions, hasLength(3));

      final single = questions[0];
      expect(single.text, 'What is 2+2?');
      expect(single.type, QuestionType.singleChoice);
      expect(single.options, ['3', '4', '5']);
      expect(single.correctAnswer, '4');
      expect(single.explanation, '2+2 equals 4.');
      expect(single.topic, 'Algebra');
      expect(single.difficulty, 1);

      // Behavioral: multiChoice packs the first correct into correctAnswer
      // and the remaining correct values into acceptableAnswers.
      final multi = questions[1];
      expect(multi.type, QuestionType.multiChoice);
      expect(multi.correctAnswer, '2');
      expect(multi.acceptableAnswers, containsAll(['3', '5']));
      expect(multi.options, containsAll(['2', '3', '4', '5']));
      expect(multi.difficulty, 2);

      final typed = questions[2];
      expect(typed.type, QuestionType.typedAnswer);
      expect(typed.correctAnswer, 'Converts light to energy');
      expect(typed.topic, 'Biology');
    });

    test('handles quoted commas and header aliases', () {
      const csv = 'question,question_type,choices,answer,feedback,topic_name,level\n'
          '"What is Paris, France known for?",singleChoice,"Art|Food|Desert",Food,"Paris is known for food.",Geography,3';

      final result = QuestionBankCsvParser.parse(csv);

      expect(result.isSuccess, isTrue);
      final question = result.data!.single;
      // The comma inside quotes must not split the field.
      expect(question.text, 'What is Paris, France known for?');
      expect(question.correctAnswer, 'Food');
      expect(question.difficulty, 3);
      expect(question.topic, 'Geography');
    });

    test('looksLikeCsvBank detects headers and rejects prose', () {
      expect(
        QuestionBankCsvParser.looksLikeCsvBank('text,type,options,correctAnswer\n'),
        isTrue,
      );
      expect(
        QuestionBankCsvParser.looksLikeCsvBank('Just some lecture notes.'),
        isFalse,
      );
      expect(QuestionBankCsvParser.looksLikeCsvBank(''), isFalse);
    });
  });

  group('QuestionBankCsvParser.parse failure paths', () {
    test('fails on empty input', () {
      final result = QuestionBankCsvParser.parse('   ');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('empty'));
    });

    test('fails when the text column is missing', () {
      final result = QuestionBankCsvParser.parse('type,options\nsingleChoice,"a|b"');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('text'));
    });

    test('fails on unknown question type', () {
      const csv = 'text,type,options,correctAnswer,explanation\n'
          '"Q?",mystery,"a|b",a,"Because."';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('unknown question type'));
    });

    test('fails when a choice row has fewer than 2 options', () {
      const csv = 'text,type,options,correctAnswer,explanation\n'
          '"Q?",singleChoice,"only-one",only-one,"Because."';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('at least 2 options'));
    });

    test('fails when the correct answer is not in options', () {
      const csv = 'text,type,options,correctAnswer,explanation\n'
          '"Q?",singleChoice,"a|b",c,"Because."';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('not in options'));
    });

    test('fails when explanation is missing', () {
      const csv = 'text,type,options,correctAnswer,explanation\n'
          '"Q?",singleChoice,"a|b",a,';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('missing explanation'));
    });

    test('fails when there are no data rows', () {
      final result = QuestionBankCsvParser.parse('text,type\n');
      expect(result.isFailure, isTrue);
    });
  });

  group('QuestionBankCsvParser coverage branches', () {
    test('looksLikeCsvBank accepts a text+type header without an answer column', () {
      expect(
        QuestionBankCsvParser.looksLikeCsvBank('text,type,options\n'),
        isTrue,
      );
      expect(QuestionBankCsvParser.looksLikeCsvBank('text,options\n'), isFalse);
    });

    test('fails when the input has no parseable rows', () {
      final result = QuestionBankCsvParser.parse(',');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('has no rows'));
    });

    test('fails when a row has empty text', () {
      const csv = 'text,type,options,correctAnswer,explanation\n'
          ',singleChoice,"a|b",a,"Because."';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('empty text'));
    });

    test('fails when a choice row is missing its correct answer', () {
      const csv = 'text,type,options,correctAnswer,explanation\n'
          '"Q?",singleChoice,"a|b",,"Because."';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isFailure, isTrue);
      expect(result.error, contains('missing correct answer'));
    });

    test('typed/math/essay rows require a correct answer but accept valid ones', () {
      for (final type in ['typedAnswer', 'mathExpression', 'essay']) {
        final csv = 'text,type,options,correctAnswer,explanation\n'
            '"Q?",$type,,,"Because."';
        final result = QuestionBankCsvParser.parse(csv);
        expect(result.isFailure, isTrue, reason: type);
        expect(result.error, contains('missing correct answer'), reason: type);
      }

      const valid = 'text,type,options,correctAnswer,explanation\n'
          '"Compute.",mathExpression,,x+1,"Because."\n'
          '"Discuss.",essay,,anything,"Because."';
      final ok = QuestionBankCsvParser.parse(valid);
      expect(ok.isSuccess, isTrue);
      expect(ok.data!.map((q) => q.type), [
        QuestionType.mathExpression,
        QuestionType.essay,
      ]);
    });

    test('accepts canvas/graph/step/file/audio rows without correct answers', () {
      const csv = 'text,type,options,correctAnswer,explanation\n'
          '"Draw.",canvas,,,"Because."\n'
          '"Plot.",graphDrawing,,,"Because."\n'
          '"Solve.",stepByStep,,,"Because."\n'
          '"Upload.",fileUpload,,,"Because."\n'
          '"Record.",audioRecording,,,"Because."';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isSuccess, isTrue);
      expect(result.data!.map((q) => q.type), [
        QuestionType.canvas,
        QuestionType.graphDrawing,
        QuestionType.stepByStep,
        QuestionType.fileUpload,
        QuestionType.audioRecording,
      ]);
    });

    test('maps type aliases and handles escaped quotes and CRLF endings', () {
      const csv = 'text,type,options,correctAnswer,explanation\r\n'
          '"What is ""two""+2?",multiple_choice,"3|4|5","4|5","Because ""math""."\r\n'
          '"Define gravity.",short_answer,,Pull,"It pulls."';
      final result = QuestionBankCsvParser.parse(csv);
      expect(result.isSuccess, isTrue);
      final questions = result.data!;
      expect(questions[0].text, 'What is "two"+2?');
      expect(questions[0].type, QuestionType.multiChoice);
      expect(questions[0].correctAnswer, '4');
      expect(questions[1].type, QuestionType.typedAnswer);
      expect(questions[1].correctAnswer, 'Pull');
    });
  });
}
