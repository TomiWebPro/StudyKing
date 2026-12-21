import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

extension QuestionTypeLocalized on QuestionType {
  /// Localized display label for this question type.
  ///
  /// Delegates to [questionTypeLabel] so every screen shares one mapping.
  String localizedLabel(AppLocalizations l10n) {
    return questionTypeLabel(this, l10n);
  }
}
