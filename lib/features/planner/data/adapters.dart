import 'package:studyking/core/data/hive_initializer.dart';

/// Compatibility entry point for Hive adapter registration.
///
/// There is exactly one adapter registry ([visitHiveAdapters] in
/// `hive_type_ids.dart`); this forwards to [HiveInitializer.registerAdapters]
/// so it can never register a divergent adapter set - in particular the legacy
/// typeId 30 union (`_CompatibleMetricAdapter`) stays the single owner of 30.
void registerPlannerAdapters() => HiveInitializer.registerAdapters();
