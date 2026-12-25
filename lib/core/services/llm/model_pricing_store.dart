import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/logger.dart';

/// Durable mirror of the catalog prices the app has learned (#393).
///
/// [TokenPricingConfig]'s table is process-local. Without this store every
/// launch forgot the prices fetched from a provider listing, so all
/// non-built-in models fell back to the meter's default price and equal token
/// counts cost the same for a cheap and a flagship model. Prices are kept in
/// the settings box as one JSON string and restored at startup before the
/// first usage is recorded.
class ModelPricingStore {
  static final Logger _logger = const Logger('ModelPricingStore');

  /// Settings-box key holding the JSON-encoded `{modelId: {input, output,
  /// cache}}` map of per-token prices.
  static const String storageKey = 'model_pricing_catalog';

  /// Registers every persisted price in [TokenPricingConfig].
  ///
  /// Returns how many models were restored. Safe to call more than once:
  /// registering the same price again is idempotent.
  static int restore() {
    var restored = 0;
    read().forEach((modelId, pricing) {
      TokenPricingConfig.registerModelPricing(modelId, (_) => pricing);
      restored++;
    });
    return restored;
  }

  /// Persists [prices] by model id, merged over prices learned earlier (a
  /// later listing of the same id wins).
  ///
  /// Returns false when the settings box is unavailable or the write failed;
  /// callers keep working with the in-memory table in that case.
  static Future<bool> save(Map<String, TokenPricingConfig> prices) async {
    if (prices.isEmpty) return true;
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) {
      _logger.w('save: settings box is not open; catalog prices not persisted');
      return false;
    }
    try {
      final box = Hive.box(HiveBoxNames.settings);
      final merged = _decode(box.get(storageKey))
        ..addAll(prices.map((id, pricing) => MapEntry(id, _encode(pricing))));
      await box.put(storageKey, jsonEncode(merged));
      return true;
    } catch (e) {
      _logger.w('save: failed to persist catalog prices', e);
      return false;
    }
  }

  /// Every persisted price, keyed by model id; empty when none were stored
  /// or the stored value is unreadable.
  static Map<String, TokenPricingConfig> read() {
    if (!Hive.isBoxOpen(HiveBoxNames.settings)) return const {};
    try {
      return _decode(Hive.box(HiveBoxNames.settings).get(storageKey)).map(
        (modelId, raw) => MapEntry(
          modelId,
          TokenPricingConfig(
            inputCostPerToken: raw['input']!,
            outputCostPerToken: raw['output']!,
            cachedInputCostPerToken: raw['cache']!,
          ),
        ),
      );
    } catch (e) {
      _logger.w('read: failed to load persisted catalog prices', e);
      return const {};
    }
  }

  static Map<String, double> _encode(TokenPricingConfig pricing) => {
        'input': pricing.inputCostPerToken,
        'output': pricing.outputCostPerToken,
        'cache': pricing.cachedInputCostPerToken,
      };

  static Map<String, Map<String, double>> _decode(Object? raw) {
    if (raw is! String || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, Map<String, double>>{};
      decoded.forEach((modelId, value) {
        if (modelId is! String || value is! Map) return;
        final input = (value['input'] as num?)?.toDouble();
        final output = (value['output'] as num?)?.toDouble();
        if (input == null || output == null) return;
        result[modelId] = {
          'input': input,
          'output': output,
          // An entry written before the cache price existed bills cached
          // input at the prompt price, never below it.
          'cache': (value['cache'] as num?)?.toDouble() ?? input,
        };
      });
      return result;
    } catch (e) {
      _logger.w('read: malformed persisted catalog prices', e);
      return {};
    }
  }
}
