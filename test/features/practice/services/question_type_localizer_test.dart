import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/features/practice/services/question_type_localizer.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

void main() {
  group('QuestionTypeLocalized', () {
    final AppLocalizations l10n = AppLocalizationsEn();

    test('delegates to the shared questionTypeLabel mapping', () {
      for (final type in QuestionType.values) {
        expect(
          type.localizedLabel(l10n),
          questionTypeLabel(type, l10n),
          reason: 'localizedLabel must not diverge from questionTypeLabel for $type',
        );
      }
    });

    test('uses the specific ARB keys instead of a generic default', () {
      expect(QuestionType.canvas.localizedLabel(l10n), 'Canvas');
      expect(QuestionType.graphDrawing.localizedLabel(l10n), 'Graph Drawing');
      expect(QuestionType.fileUpload.localizedLabel(l10n), 'File Upload');
      expect(QuestionType.audioRecording.localizedLabel(l10n), 'Audio Recording');
    });

    test('singleChoice returns Multiple Choice', () {
      expect(QuestionType.singleChoice.localizedLabel(l10n), 'Multiple Choice');
    });

    test('multiChoice returns Multiple Select', () {
      expect(QuestionType.multiChoice.localizedLabel(l10n), 'Multiple Select');
    });

    test('typedAnswer returns Text Answer', () {
      expect(QuestionType.typedAnswer.localizedLabel(l10n), 'Text Answer');
    });

    test('essay returns Essay', () {
      expect(QuestionType.essay.localizedLabel(l10n), 'Essay');
    });

    test('stepByStep returns Step-by-Step', () {
      expect(QuestionType.stepByStep.localizedLabel(l10n), 'Step-by-Step');
    });

    test('mathExpression returns Math', () {
      expect(QuestionType.mathExpression.localizedLabel(l10n), 'Math');
    });

    test('fileUpload returns File Upload', () {
      expect(QuestionType.fileUpload.localizedLabel(l10n), 'File Upload');
    });

    test('audioRecording returns Audio Recording', () {
      expect(QuestionType.audioRecording.localizedLabel(l10n), 'Audio Recording');
    });

    test('all QuestionType values have a label (exhaustive coverage)', () {
      for (final type in QuestionType.values) {
        expect(type.localizedLabel(l10n), isNotEmpty);
      }
    });

    test('fileUpload and audioRecording have distinct specific labels', () {
      expect(
        QuestionType.fileUpload.localizedLabel(l10n),
        isNot(equals(QuestionType.audioRecording.localizedLabel(l10n))),
      );
      expect(
        QuestionType.fileUpload.localizedLabel(l10n),
        isNot(equals(l10n.questionTypeDefault)),
      );
      expect(
        QuestionType.audioRecording.localizedLabel(l10n),
        isNot(equals(l10n.questionTypeDefault)),
      );
    });

    group('error-state: exhaustive coverage', () {
      test('no QuestionType value throws when calling localizedLabel', () {
        for (final type in QuestionType.values) {
          expect(
            () => type.localizedLabel(l10n),
            returnsNormally,
          );
        }
      });
    });
  });
}
