import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/extraction/ocr_engine.dart';
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider;

/// User-selectable OCR strategy (Fast / Accurate / Hybrid).
///
/// Derived from the persisted [settingsProvider] value so the mode chosen
/// in Settings survives restarts and is what ingestion uses. Writes go
/// through `settingsProvider.notifier.updateSettings(...)` with
/// `SettingsUpdate(ocrMode: ...)`; this provider is read-only.
final ocrModeProvider = Provider<OcrMode>((ref) {
  return ref.watch(settingsProvider).ocrModeEnum;
});
