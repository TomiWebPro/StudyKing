import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/logger.dart';

abstract class OnboardingStorage {
  Future<bool> getBool(String key, {bool defaultValue = false});
  Future<void> setBool(String key, bool value);
}

class HiveOnboardingStorage implements OnboardingStorage {
  static final _logger = const Logger('HiveOnboardingStorage');

  @override
  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    try {
      final box = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      final value = box.get(key, defaultValue: defaultValue);
      if (value is bool) return value;
      if (value != null) {
        _logger.w('Non-boolean value for key $key: $value');
      }
      return defaultValue;
    } catch (e) {
      _logger.w('Failed to read onboarding key', e);
      return defaultValue;
    }
  }

  @override
  Future<void> setBool(String key, bool value) async {
    try {
      final box = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      await box.put(key, value);
    } catch (e, stackTrace) {
      // Propagate so OnboardingService can return Result.failure;
      // swallowing here made a failed write look like success and
      // the dialog navigated away although nothing was persisted.
      _logger.w('Failed to write onboarding key', e, stackTrace);
      rethrow;
    }
  }
}

class InMemoryOnboardingStorage implements OnboardingStorage {
  static final _logger = const Logger('InMemoryOnboardingStorage');

  final Map<String, dynamic> _store;

  InMemoryOnboardingStorage([Map<String, bool>? initial])
      : _store = Map<String, dynamic>.from(initial ?? {});

  Map<String, dynamic> get store => _store;

  @override
  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    final value = _store[key];
    if (value is bool) return value;
    if (value != null) {
      _logger.w('Non-boolean value for key $key: $value');
    }
    return defaultValue;
  }

  @override
  Future<void> setBool(String key, bool value) async {
    _store[key] = value;
  }
}
