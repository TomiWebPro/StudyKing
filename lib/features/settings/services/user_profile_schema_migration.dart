import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/settings/data/models/user_profile_model.dart';

/// Versioned backfill for the profile box (#2267).
///
/// Old records lack fields added after they were written. The adapter
/// decodes them with the model's documented defaults so nothing is lost,
/// and this migration persists the upgraded record once, instead of
/// re-deriving the defaults on every read. Corrupt records are left
/// untouched: their read surfaces as `Result.failure` at the repository
/// boundary rather than a defaulted profile.
class UserProfileSchemaMigration {
  static final Logger _logger = const Logger('UserProfileSchemaMigration');

  static Future<Result<void>> backfillMissingFields() async {
    try {
      if (!Hive.isBoxOpen(HiveBoxNames.profile)) {
        return Result.success(null);
      }
      final box = Hive.box(HiveBoxNames.profile);
      var upgraded = 0;
      for (final key in box.keys.toList()) {
        try {
          final value = box.get(key);
          if (value is UserProfile) {
            // Re-saving the decoded value persists the backfilled defaults.
            await box.put(key, value);
            upgraded++;
          }
        } catch (e) {
          _logger.w(
            'Left corrupt profile record "$key" for the repository '
            'boundary to report',
            e,
          );
        }
      }
      if (upgraded > 0) {
        await box.flush();
        _logger.i('Backfilled $upgraded profile record(s) to the current schema');
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Profile schema backfill failed', e);
      return Result.failure(e.toString());
    }
  }
}
