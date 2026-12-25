import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/settings/presentation/backup_box_labels.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  group('backup box display names', () {
    for (final locale in const [Locale('en'), Locale('es')]) {
      test('every backup box has a localized name in ${locale.languageCode}', () {
        final l10n = lookupAppLocalizations(locale);
        final names = backupBoxDisplayNames(l10n);

        for (final box in HiveBoxNames.allBackupBoxes) {
          expect(names[box], isNotNull,
              reason: '$box is in allBackupBoxes but has no localized display name');
          expect(backupBoxDisplayName(l10n, box), isNot(box),
              reason: '$box falls back to its raw storage key');
        }
      });
    }

    test('boxes outside the backup set fall back to the raw storage key', () {
      final l10n = lookupAppLocalizations(const Locale('en'));

      expect(backupBoxDisplayName(l10n, 'not_a_real_box'), 'not_a_real_box');
    });
  });
}
