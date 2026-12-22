import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

abstract class OnboardingStorage {
  Future<Result<bool>> getBool(String key, {bool defaultValue = false});
  Future<Result<void>> setBool(String key, bool value);
}

class HiveOnboardingStorage implements OnboardingStorage {
  static final Logger _logger = const Logger('HiveOnboardingStorage');

  @override
  Future<Result<bool>> getBool(String key,
      {bool defaultValue = false}) async {
    return Result.capture(() async {
      final box = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
      final value = box.get(key, defaultValue: defaultValue);
      if (value is bool) return value;
      if (value != null) {
        _logger.w('Non-boolean value for key $key: $value');
      }
      return defaultValue;
    }, context: 'HiveOnboardingStorage.getBool');
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    return Result.capture(() async {
      try {
        final box = await HiveInitializer.box<dynamic>(HiveBoxNames.settings);
        await box.put(key, value);
      } catch (e, stackTrace) {
        // Propagate into the Result failure; swallowing here made a failed
        // write look like success and the dialog navigated away although
        // nothing was persisted.
        _logger.w('Failed to write onboarding key', e, stackTrace);
        rethrow;
      }
    }, context: 'HiveOnboardingStorage.setBool');
  }
}

class InMemoryOnboardingStorage implements OnboardingStorage {
  static final Logger _logger = const Logger('InMemoryOnboardingStorage');

  final Map<String, dynamic> _store;

  InMemoryOnboardingStorage([Map<String, bool>? initial])
      : _store = Map<String, dynamic>.from(initial ?? {});

  Map<String, dynamic> get store => _store;

  @override
  Future<Result<bool>> getBool(String key,
      {bool defaultValue = false}) async {
    final value = _store[key];
    if (value is bool) return Result.success(value);
    if (value != null) {
      _logger.w('Non-boolean value for key $key: $value');
    }
    return Result.success(defaultValue);
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    _store[key] = value;
    return Result.success(null);
  }
}
