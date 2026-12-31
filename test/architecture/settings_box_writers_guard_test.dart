import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';

/// Files that write the shared settings box, mapped to receiver names that
/// refer to that box inside the file. Locals assigned from
/// `Hive.box(HiveBoxNames.settings)` are found by the scan itself (#4132);
/// list here the fields and parameters it cannot see. This is not dataflow:
/// a box passed on under another name still needs an entry.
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
  'lib/features/settings/services/data_backup_service.dart': {'box'},
};

/// Write sites whose key is a parameter, with the reason the restore contract
/// does not declare it. Values written through these sites are scalars, which
/// the contract's uncontracted-key fallback accepts.
const Map<String, String> parameterKeyExemptions = {
  'lib/features/settings/services/data_backup_service.dart:'
          'Map<dynamic':
      'the restore itself, writing records the contract already accepted',
  'lib/features/settings/services/data_backup_service.dart:'
          '{DataBackupService.restoreJournalKey: journal}':
      'restore-journal box, not the settings box',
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
  // engagement_scheduler's local alias of _schedulerLastRunKey.
  'schedulerBoxKey': 'scheduler_last_run',
  'SettingsService.mentorLastCheckinKey': 'mentor_last_checkin',
  'SettingsService.wellbeingRemindersKey': 'wellbeing_reminders',
};

const _probeSource =
    'schedulerBox = await Hive.box<dynamic>(HiveBoxNames.settings);\n'
    "final value = Hive.box(HiveBoxNames.settings).get('read');\n"
    "schedulerBox.put('a', <String>[]);\n"
    "schedulerBox.putAll({'b': 1});\n"
    "schedulerBox['c'] = 1;\n"
    "if (schedulerBox['read'] == 1) value.put('not the box', 1);\n"
    "Hive.box(HiveBoxNames.settings).put('d', 1);\n";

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

final RegExp _directWrite = RegExp(
  r'Hive(?:Initializer)?\.box(?:<dynamic>)?\(\s*HiveBoxNames\.settings\s*\)'
  r'\s*(\.put\(|\.putAll\(|\[(?=[^\]]*\]\s*=(?!=)))',
);

/// Locals assigned the settings box itself (also through a ternary or await).
Set<String> assignedReceivers(String source) => RegExp(
  r'(\w+)\s*=(?!=)[^;=]*?Hive(?:Initializer)?\.box(?:<dynamic>)?'
  r'\(\s*HiveBoxNames\.settings\s*\)(?!\s*[.\[])',
).allMatches(source).map((match) => match.group(1)!).toSet();

/// The first argument (the key, or the whole map for `putAll`) of every write
/// to the settings box in [source]: `put`, `putAll` and `box[key] = value`.
Set<String> settingsWrites(String source, Set<String> receivers) {
  final names = {...receivers, ...assignedReceivers(source)};
  return {
    for (final match in _directWrite.allMatches(source))
      firstArgument(source, match.end),
    for (final match in RegExp(
      r'(\w+)(\.put\(|\.putAll\(|\[(?=[^\]\n]*\]\s*=(?!=)))',
    ).allMatches(source))
      if (names.contains(match.group(1))) firstArgument(source, match.end),
  };
}

void main() {
  test('the scan sees derived receivers, putAll and index writes (#4132)', () {
    expect(
      settingsWrites(_probeSource, const {}),
      {"'a'", "{'b': 1}", "'c'", "'d'"},
    );
  });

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
      final aliases = settingsBoxReceivers[path];
      final writes = settingsWrites(source, aliases ?? const <String>{});
      if (aliases == null) {
        if (writes.isNotEmpty) {
          violations.add(
            '$path writes the settings box but is not listed in '
            'settingsBoxReceivers (settings_box_writers_guard_test.dart)',
          );
        }
        continue;
      }

      final constants = constStrings(source);

      for (final argument in writes) {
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
