import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/llm/llm_model_service.dart';
import 'package:studyking/core/services/llm/model_pricing_store.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';

void main() {
  setUpAll(() {
    Hive.init(
      Directory.systemTemp.createTempSync('model_pricing_store_test_').path,
    );
  });

  setUp(TokenPricingConfig.clearModelPricing);

  tearDown(() async {
    TokenPricingConfig.clearModelPricing();
    if (Hive.isBoxOpen(HiveBoxNames.settings)) {
      await Hive.box(HiveBoxNames.settings).deleteFromDisk();
    }
  });

  TokenPricingConfig price(double input, double output, [double? cache]) =>
      TokenPricingConfig(
        inputCostPerToken: input,
        outputCostPerToken: output,
        cachedInputCostPerToken: cache ?? input,
      );

  AiModel priced(
    String id, {
    required double input,
    required double output,
    double? cache,
  }) =>
      AiModel.fromOpenRouter({
        'id': id,
        'pricing': {
          'prompt': '$input',
          'completion': '$output',
          if (cache != null) 'input_cache_read': '$cache',
        },
      });

  test('restore prices models learned in a previous process', () async {
    await Hive.openBox(HiveBoxNames.settings);
    final cheap = priced('vendor/cheap', input: 0.000001, output: 0.000002);
    final flagship = priced('vendor/flagship', input: 0.00001, output: 0.00003);
    expect(await learnCatalogPricing([cheap, flagship]), 2);

    // A fresh process starts from the built-in table only.
    TokenPricingConfig.clearModelPricing();
    expect(
      TokenPricingConfig.pricingFor('vendor/cheap', DateTime.now()),
      isNull,
    );

    expect(ModelPricingStore.restore(), 2);

    final meter = LlmUsageMeter();
    final cheapCost = meter
        .recordUsage(
          id: 'cheap',
          feature: 'chat',
          modelId: 'vendor/cheap',
          inputTokens: 1000,
          outputTokens: 500,
        )
        .cost;
    final flagshipCost = meter
        .recordUsage(
          id: 'flagship',
          feature: 'chat',
          modelId: 'vendor/flagship',
          inputTokens: 1000,
          outputTokens: 500,
        )
        .cost;
    expect(flagshipCost, greaterThan(cheapCost));
  });

  test('save merges over earlier prices and a later listing wins', () async {
    await Hive.openBox(HiveBoxNames.settings);
    await ModelPricingStore.save({'vendor/a': price(0.000001, 0.000002)});
    await ModelPricingStore.save({
      'vendor/a': price(0.000003, 0.000004),
      'vendor/b': price(0.000005, 0.000006),
    });

    TokenPricingConfig.clearModelPricing();
    expect(ModelPricingStore.restore(), 2);
    expect(
      TokenPricingConfig.pricingFor('vendor/a', DateTime.now())!
          .inputCostPerToken,
      0.000003,
    );
    expect(
      TokenPricingConfig.pricingFor('vendor/b', DateTime.now())!
          .inputCostPerToken,
      0.000005,
    );
  });

  test('learnCatalogPricing registers and persists in one step', () async {
    await Hive.openBox(HiveBoxNames.settings);
    final registered = await learnCatalogPricing(
      [priced('vendor/a', input: 0.000001, output: 0.000002)],
    );
    expect(registered, 1);

    TokenPricingConfig.clearModelPricing();
    expect(ModelPricingStore.restore(), 1);
  });

  test('free local models are registered but not persisted', () async {
    await Hive.openBox(HiveBoxNames.settings);
    expect(
      await learnCatalogPricing([
        AiModel.fromOllama({'name': 'llama3'})
      ]),
      1,
    );
    expect(ModelPricingStore.read(), isEmpty);
  });

  test('malformed stored value is ignored', () async {
    final box = await Hive.openBox(HiveBoxNames.settings);
    await box.put(ModelPricingStore.storageKey, 'not json {{{');
    expect(ModelPricingStore.read(), isEmpty);
    expect(ModelPricingStore.restore(), 0);
  });

  test('cache price falls back to the prompt price', () async {
    final box = await Hive.openBox(HiveBoxNames.settings);
    // An entry written before the cache price existed.
    await box.put(
      ModelPricingStore.storageKey,
      '{"vendor/a":{"input":0.000001,"output":0.000002}}',
    );
    expect(ModelPricingStore.restore(), 1);
    expect(
      TokenPricingConfig.pricingFor('vendor/a', DateTime.now())!
          .cachedInputCostPerToken,
      0.000001,
    );
  });

  test('save without an open settings box fails closed without throwing',
      () async {
    final registered = await learnCatalogPricing(
      [priced('vendor/a', input: 0.000001, output: 0.000002)],
    );
    expect(registered, 1);
    // The persist failed (no box), but the in-memory table still prices this
    // process correctly.
    expect(
      TokenPricingConfig.pricingFor('vendor/a', DateTime.now())!
          .inputCostPerToken,
      0.000001,
    );
    expect(
      await ModelPricingStore.save({'vendor/b': price(0.000001, 0.000002)}),
      isFalse,
    );
  });
}
