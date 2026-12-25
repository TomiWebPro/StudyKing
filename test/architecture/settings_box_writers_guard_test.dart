import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

/// Files that write the shared settings box, mapped to the local receiver
/// names that always refer to that box inside the file.
///
/// The settings box is a `Box<dynamic>` shared by several features. The
/// backup restore contract (`DataBackupService._settingsKeyContracts`) must
/// accept every shape these writers store; a shape it rejects aborts the
/// whole restore. Whenever a file that opens `HiveBoxNames.settings` starts
/// writing to it, list it here so its keys are checked too.
const Map<String, Set<String>> settingsBoxReceivers = {
  'lib/core/services/settings_service.dart': {'box'},
  'lib/core/services/prep_budget_repository.dart': {'_box', 'box'},
  'lib/core/services/engagement_scheduler.dart': {'box'},
  'lib/features/onboarding/services/onboarding_storage.dart': {'box'},
  'lib/features/settings/data/repositories/settings_repository.dart': {
    '_settingsBox',
    'box',
  },
  'lib/features/settings/presentation/settings_screen.dart': {'box'},
  'lib/core/services/llm/model_pricing_store.dart': {'box'},
  'lib/main.dart': {'box'},
};

/// Write sites whose key is a parameter, with the reason the restore contract
/// does not declare it. Values written through these sites are scalars, which
/// the contract's uncontracted-key fallback accepts.
const Map<String, String> parameterKeyExemptions = {
  'lib/core/services/prep_budget_repository.dart:key':
      'a failed save writes back what it read from these same keys, each '
      'declared (#4025)',
  'lib/features/onboarding/services/onboarding_storage.dart:key':
      'onboarding flags are booleans (HiveOnboardingStorage.setBool)',
  'lib/features/settings/presentation/settings_screen.dart:key':
      'SR config ints, each declared: srMinIntervalDays, srMaxIntervalDays, '
      'srDailyReviewLimit',
  'lib/main.dart:key':
      'API-key banner dismissal writes int apiKeyBannerDismissedTime and '
      'bool apiKeyBannerPermanentlyDismissed',
  'lib/features/settings/data/repositories/settings_repository.dart:'
          '_currentProfileKey':
      'profile-box key (saveProfileData/updateProfile), not the settings box',
  'lib/features/settings/data/repositories/settings_repository.dart:'
          'profile.id':
      'profile-box record key (saveProfileData), not the settings box',
  'lib/features/settings/data/repositories/settings_repository.dart:'
          'value.id':
      'profile-box record key (profile update), not the settings box',
  'lib/features/settings/data/repositories/settings_repository.dart:'
          'entry.key':
      'transaction rollback writes back the entries it snapshotted from '
      'this same box: every key keeps the shape its own writer stored '
      '(declared in the contract above, or accepted by the uncontracted '
      'fallback), and no new key is introduced',
};

/// Settings keys named by a constant declared outside the scanned file.
const Map<String, String> externalKeyConstants = {
  'SettingsService.mentorLastCheckinKey': 'mentor_last_checkin',
  'SettingsService.wellbeingRemindersKey': 'wellbeing_reminders',
};

/// Reads the first argument of a call whose `(` ends at [start].
String firstArgument(String source, int start) {
  var depth = 0;
  var quote = '';
  for (var i = start; i < source.length; i++) {
    final char = source[i];
    if (quote.isNotEmpty) {
      if (char == quote && source[i - 1] != r'\') quote = '';
      continue;
    }
    if (char == "'" || char == '"') {
      quote = char;
    } else if (char == '(' || char == '[' || char == '{') {
      depth++;
    } else if (char == ')' || char == ']' || char == '}') {
      if (depth == 0) return source.substring(start, i);
      depth--;
    } else if (char == ',' && depth == 0) {
      return source.substring(start, i);
    }
  }
  return source.substring(start);
}

/// File-local `const String name = 'value'` declarations, including
/// `static const` ones and values split over several lines.
Map<String, String> constStrings(String source) {
  final result = <String, String>{};
  for (final match in RegExp(
    r"""const String\s+(\w+)\s*=\s*'([^']*)'""",
  ).allMatches(source)) {
    result[match.group(1)!] = match.group(2)!;
  }
  return result;
}

void main() {
  test('every settings-box write in lib/ has a declared restore shape', () {
    final declared = DataBackupService.declaredSettingsKeys.toSet();
    final violations = <String>[];
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    for (final file in dartFiles) {
      final path = file.path.replaceAll(r'\', '/');
      final source = file.readAsStringSync();
      final aliases = settingsBoxReceivers[path] ?? const <String>{};
      final opensSettingsBox = RegExp(
        r'Hive(?:Initializer)?\.box(?:<dynamic>)?\(HiveBoxNames\.settings\)',
      ).hasMatch(source);

      if (aliases.isEmpty && opensSettingsBox && source.contains('.put(')) {
        violations.add(
          '$path writes the settings box but is not listed in '
          'settingsBoxReceivers (settings_box_writers_guard_test.dart)',
        );
        continue;
      }
      if (aliases.isEmpty) continue;

      final constants = constStrings(source);
      final writes = <String, int>{};
      final directChain = RegExp(
        r'Hive(?:Initializer)?\.box(?:<dynamic>)?\(HiveBoxNames\.settings\)'
        r'\s*\.put\(',
      );
      for (final match in directChain.allMatches(source)) {
        writes[firstArgument(source, match.end)] = match.start;
      }
      for (final match in RegExp(
        r'([A-Za-z_][A-Za-z0-9_]*)\.put\(',
      ).allMatches(source)) {
        if (!aliases.contains(match.group(1))) continue;
        writes[firstArgument(source, match.end)] = match.start;
      }

      for (final argument in writes.keys) {
        final expression = argument.trim();
        final exemption = parameterKeyExemptions['$path:$expression'];
        final literal = RegExp(r"^'([^']*)'$").firstMatch(expression);
        final key =
            literal?.group(1) ??
            constants[expression] ??
            externalKeyConstants[expression];
        if (key == null) {
          if (exemption == null) {
            violations.add(
              '$path writes the settings box with key `$expression`; '
              'declare it in DataBackupService or add a documented '
              'parameterKeyExemptions entry',
            );
          }
          continue;
        }
        if (!declared.contains(key) && exemption == null) {
          violations.add(
            '$path writes settings key "$key" but '
            'DataBackupService._settingsKeyContracts has no entry for it',
          );
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'A settings-box write whose shape the restore contract does '
          'not declare aborts the whole restore with '
          '"Invalid backup record in settings (<key>)".\n'
          '${violations.join('\n')}',
    );
  });
}
