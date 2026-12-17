import 'package:flutter/foundation.dart';

@immutable
class ModelPrice {
  final String modelId;
  final double inputPrice;
  final double outputPrice;
  final double cacheReadPrice;
  final int contextWindow;

  const ModelPrice({
    required this.modelId,
    required this.inputPrice,
    required this.outputPrice,
    required this.cacheReadPrice,
    required this.contextWindow,
  });

  Map<String, dynamic> toJson() {
    return {
      'modelId': modelId,
      'inputPrice': inputPrice,
      'outputPrice': outputPrice,
      'cacheReadPrice': cacheReadPrice,
      'contextWindow': contextWindow,
    };
  }

  factory ModelPrice.fromJson(Map<String, dynamic> json) {
    return ModelPrice(
      modelId: json['modelId'],
      inputPrice: double.tryParse(json['inputPrice']?.toString() ?? '0.0') ?? 0.0,
      outputPrice: double.tryParse(json['outputPrice']?.toString() ?? '0.0') ?? 0.0,
      cacheReadPrice: double.tryParse(json['cacheReadPrice']?.toString() ?? '0.0') ?? 0.0,
      contextWindow: json['contextWindow']?.toInt() ?? 4096,
    );
  }

  /// Value equality over all five fields, so two equal-valued non-const
  /// instances (e.g. parsed from the same JSON) compare and hash equal and
  /// can be used in [Set]/[Map] and equality-based change detection (#1704).
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelPrice &&
          runtimeType == other.runtimeType &&
          modelId == other.modelId &&
          inputPrice == other.inputPrice &&
          outputPrice == other.outputPrice &&
          cacheReadPrice == other.cacheReadPrice &&
          contextWindow == other.contextWindow;

  @override
  int get hashCode => Object.hash(
        modelId,
        inputPrice,
        outputPrice,
        cacheReadPrice,
        contextWindow,
      );
}

@immutable
class DynamicModel {
  final String provider;
  final String modelName;
  final String providerDisplayName;
  final bool pricesFetched;
  final List<ModelPrice> prices;
  final Map<String, dynamic> metadata;

  DynamicModel({
    required this.provider,
    required this.modelName,
    required this.providerDisplayName,
    this.pricesFetched = false,
    List<ModelPrice>? prices,
    Map<String, dynamic>? metadata,
  })  : prices = prices ?? <ModelPrice>[],
        metadata = metadata ?? {};

  ModelPrice getBestPrice() {
    if (prices.isEmpty) {
      return ModelPrice(
        modelId: modelName,
        inputPrice: 0.0,
        outputPrice: 0.0,
        cacheReadPrice: 0.0,
        contextWindow: 4096,
      );
    }
    return prices.fold<ModelPrice>(prices[0], (best, current) {
      final bestTotal = best.inputPrice + best.outputPrice;
      final currentTotal = current.inputPrice + current.outputPrice;
      return currentTotal < bestTotal ? current : best;
    });
  }

  double calculateCost(int inputTokens, int outputTokens) {
    if (prices.isEmpty) return 0.0;
    final model = getBestPrice();
    return ((inputTokens * model.inputPrice) + (outputTokens * model.outputPrice)) / 1000000;
  }

  /// Value equality over everything that affects a model's behaviour:
  /// [provider], [modelName], [pricesFetched], [prices] and [metadata].
  /// [providerDisplayName] is a presentation-only label and is deliberately
  /// excluded so a rename does not look like a model change. Including
  /// [prices]/[pricesFetched] means a price refresh is visible to
  /// equality-based change detection instead of being silently ignored
  /// (#1704).
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DynamicModel &&
          runtimeType == other.runtimeType &&
          provider == other.provider &&
          modelName == other.modelName &&
          pricesFetched == other.pricesFetched &&
          listEquals(prices, other.prices) &&
          mapEquals(metadata, other.metadata);

  @override
  int get hashCode => Object.hash(
        provider,
        modelName,
        pricesFetched,
        Object.hashAll(prices),
        Object.hashAllUnordered(
          metadata.entries.map((entry) => Object.hash(entry.key, entry.value)),
        ),
      );

  @override
  String toString() => 'Model($modelName, fetched:$pricesFetched)';
}

@immutable
class OpenRouterRequest {
  final String model;
  final List<Map<String, dynamic>> messages;
  final double? temperature;
  final int? maxTokens;
  final double? topP;
  final bool? stream;
  final String? apiKey;
  final String? extraHeaderKey;

  const OpenRouterRequest({
    required this.model,
    required this.messages,
    this.temperature,
    this.maxTokens,
    this.topP,
    this.stream = false,
    this.apiKey,
    this.extraHeaderKey,
  });

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> json = {
      'model': model,
      'messages': messages,
      'temperature': temperature ?? 0.7,
      'stream': stream,
    };
    if (maxTokens != null) json['max_tokens'] = maxTokens;
    if (topP != null) json['top_p'] = topP;
    return json;
  }

  @override
  String toString() {
    return 'Request(model: $model, messages: ${messages.length})';
  }
}

@immutable
class OpenRouterResponse {
  final String id;
  final String object;
  final int created;
  final List<Message> choices;
  final Map<String, dynamic> usage;
  final int effectiveDurationMs;
  final Map<String, dynamic> promptTokensDetails;

  const OpenRouterResponse({
    required this.id,
    required this.object,
    required this.created,
    required this.choices,
    required this.usage,
    required this.effectiveDurationMs,
    required this.promptTokensDetails,
  });

  factory OpenRouterResponse.fromJson(Map<String, dynamic> json) {
    final List<Message> choices = (json['choices'] as List?)
        ?.map((item) => Message.fromJson(item as Map<String, dynamic>))
        .toList() ?? [];

    return OpenRouterResponse(
      id: json['id'],
      object: json['object'] ?? 'chat.completion',
      created: json['created']?.toInt() ?? 0,
      choices: choices,
      usage: json['usage'] ?? {},
      effectiveDurationMs: json['effective_duration_ms'] ?? 0,
      promptTokensDetails: json['prompt_tokens_details'] ?? {},
    );
  }

  Message? getAssistantResponse() {
    if (choices.isEmpty) return null;
    return choices[0];
  }

  @override
  String toString() {
    return 'Response(choices: ${choices.length}, id: $id)';
  }
}

@immutable
class Message {
  final String role;
  final String content;
  final Map<String, dynamic>? reasoning;
  final Map<String, dynamic>? tool;
  final Map<String, dynamic>? index;
  final Map<String, dynamic>? finish;

  const Message({
    this.role = '',
    this.content = '',
    this.reasoning,
    this.tool,
    this.index,
    this.finish,
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    return Message(
      role: json['role'] ?? 'unknown',
      content: json['content'] ?? '',
      reasoning: json['reasoning'] as Map<String, dynamic>?,
      tool: json['tool'] as Map<String, dynamic>?,
      index: json['index'] as Map<String, dynamic>?,
      finish: json['finish'] as Map<String, dynamic>?,
    );
  }

  @override
  String toString() => 'Message(role: $role, content: ${content.length} chars)';
}
