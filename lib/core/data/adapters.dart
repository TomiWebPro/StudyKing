import 'package:hive_flutter/hive_flutter.dart';
import 'adapters/learning_preference_adapter.dart';

void registerCoreDataAdapters() {
  // Guard on the adapter's own typeId instead of a literal, so renumbering
  // the adapter can never silently skip its registration (#1385).
  final adapter = LearningPreferenceAdapter();
  if (!Hive.isAdapterRegistered(adapter.typeId)) {
    Hive.registerAdapter(adapter);
  }
}
