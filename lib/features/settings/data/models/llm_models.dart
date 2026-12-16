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

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DynamicModel &&
          runtimeType == other.runtimeType &&
          provider == other.provider &&
          modelName == other.modelName;

  @override
  int get hashCode => Object.hash(provider, modelName);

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
    // OpenAI-compatible wire shape: each entry is a choice
    // `{index, message: {role, content, ...}, finish_reason}`, so the message
    // body lives one level down and the choice-level fields must be merged
    // back in for [Message]. Parsing the choice itself as a message used to
    // read role/content from the wrong level and cast the integer `index` to
    // a Map (TypeError on every real response).
    final rawChoices = json['choices'];
    final List<Message> choices = rawChoices is List
        ? rawChoices.whereType<Map>().map((item) {
            final choice = Map<String, dynamic>.from(item);
            final message = choice['message'];
            return Message.fromJson({
              if (message is Map) ...Map<String, dynamic>.from(message),
              'index': choice['index'],
              'finish_reason': choice['finish_reason'],
            });
          }).toList()
        : [];

    final rawUsage = json['usage'];
    final usage = rawUsage is Map
        ? Map<String, dynamic>.from(rawUsage)
        : <String, dynamic>{};
    // Cached prompt tokens are nested in the usage block on the wire; the
    // response top level never carries them.
    final rawPromptTokensDetails = usage['prompt_tokens_details'];

    return OpenRouterResponse(
      id: json['id'] as String? ?? '',
      object: json['object'] as String? ?? 'chat.completion',
      created: (json['created'] as num?)?.toInt() ?? 0,
      choices: choices,
      usage: usage,
      effectiveDurationMs: (json['effective_duration_ms'] as num?)?.toInt() ?? 0,
      promptTokensDetails: rawPromptTokensDetails is Map
          ? Map<String, dynamic>.from(rawPromptTokensDetails)
          : <String, dynamic>{},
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

  /// Provider-specific reasoning payload, kept opaque because providers
  /// disagree on its shape (plain string, map, or list of details).
  final Object? reasoning;

  /// Tool calls requested by the model, in the OpenAI `tool_calls` shape.
  final List<dynamic>? toolCalls;

  /// Position of this choice in the response's `choices` array.
  final int? index;

  /// Why the model stopped (`stop`, `length`, `tool_calls`, ...).
  final String? finishReason;

  const Message({
    this.role = '',
    this.content = '',
    this.reasoning,
    this.toolCalls,
    this.index,
    this.finishReason,
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    final rawIndex = json['index'];
    return Message(
      role: json['role'] as String? ?? 'unknown',
      content: json['content'] as String? ?? '',
      reasoning: json['reasoning'],
      toolCalls: json['tool_calls'] as List?,
      index: rawIndex is int ? rawIndex : null,
      finishReason: json['finish_reason'] as String?,
    );
  }

  @override
  String toString() => 'Message(role: $role, content: ${content.length} chars)';
}
