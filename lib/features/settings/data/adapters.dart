import 'package:hive_flutter/hive_flutter.dart';
import 'adapters/legacy_safe_settings_box_adapter.dart';
import 'adapters/retired_accessibility_preferences_adapter.dart';
import 'models/user_profile_model.dart';

/// Registers every Hive adapter owned by the settings feature.
///
/// Each registration is guarded by [Hive.isAdapterRegistered] so calling this
/// after the app's Hive initializer (which registers the whole schema) is a
/// no-op instead of a duplicate-registration error. Registering only the
/// settings box left profile boxes unreadable ("unknown typeId: 10") for any
/// caller trusting this helper (#1374).
void registerSettingsAdapters() {
  if (!Hive.isAdapterRegistered(4)) {
    // Legacy-safe read (#651): same typeId and generated write, tolerant of
    // fields added after a record was persisted.
    Hive.registerAdapter(LegacySafeSettingsBoxAdapter());
  }
  if (!Hive.isAdapterRegistered(10)) {
    Hive.registerAdapter(UserProfileAdapter());
  }
  if (!Hive.isAdapterRegistered(34)) {
    Hive.registerAdapter(RetiredAccessibilityPreferencesAdapter());
  }
}
