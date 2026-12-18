import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/constants/token_pricing_config.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/core/services/jev_document_service.dart';

void main() {
  const topics = ['Biología', 'Physics'];
  const feature = 'pdf_ingestion';
  http.Response answer({
    String choice = 't0',
    double confidence = .90,
    Map<String, double> scores = const {'t0': .9, 't1': .05, 'unsure': .05},
  }) => http.Response(
    jsonEncode({
      'answers': {
        'topic': {
          'type': 'choice',
          'choice': choice,
          'confidence': confidence,
          'probabilities': scores,
        },
      },
      'usage': {'input_tokens': 123, 'output_tokens': 0},
    }),
    200,
  );

  test(
    'sends a bounded choice and meters both accepted and uncertain answers',
    () async {
      final meter = LlmUsageMeter();
      addTearDown(meter.dispose);
      final requests = <http.Request>[];
      final classifier = JevDocumentService(
        key: const ApiCredential('separate-key'),
        client: MockClient((req) async {
          requests.add(req);
          return answer(confidence: requests.length == 1 ? .9 : .899);
        }),
        meter: meter,
      );
      final selected = await classifier.classify(
        'células',
        topics,
        feature: feature,
      );
      expect(selected.data, (title: 'Biología', confidence: .9));
      final req = requests.single;
      expect(req.method, 'POST');
      expect(req.url.toString(), 'https://api.typesafe.ai/v1/systemone');
      expect(req.headers['Authorization'], 'Bearer separate-key');
      final body = jsonDecode(utf8.decode(req.bodyBytes));
      expect(body['state'], 'células');
      expect(body['model'], 'jev-1.16.0');
      expect(body['questions']['topic']['type'], 'choice');
      expect(body['questions']['topic']['criteria']['t0'], 'Biología');
      expect(body['questions']['topic']['criteria'], contains('unsure'));
      final uncertain = await classifier.classify(
        'other',
        topics,
        feature: feature,
      );
      expect(uncertain.data, isNull);
      expect(meter.getRecords(feature: feature).length, 2);
      expect(meter.getTotalTokens(), 246);
    },
  );

  test(
    'abstains on unknown labels, invalid scores, HTTP errors or malformed data',
    () async {
      for (final response in [
        answer(choice: 'unsure', scores: {'t0': 0, 't1': 0, 'unsure': 1}),
        answer(choice: 'Biología'),
        answer(confidence: .99, scores: {'t0': .52, 't1': .47, 'unsure': .01}),
        answer(confidence: 1.1),
        answer(scores: {'t0': .1, 't1': .8, 'unsure': .1}),
        answer(scores: {'t0': .99}),
        http.Response('broken', 200),
        http.Response('{}', 200),
        http.Response('busy', 429),
        http.Response('denied', 401),
      ]) {
        final classifier = JevDocumentService(
          key: const ApiCredential('key'),
          client: MockClient((_) async => response),
        );
        expect(
          (await classifier.classify('text', topics, feature: feature)).data,
          isNull,
        );
      }
    },
  );

  test('times out even if the response never arrives', () async {
    final classifier = JevDocumentService(
      key: const ApiCredential('key'),
      client: MockClient((_) => Completer<http.Response>().future),
      descriptor: JevClassifierDescriptor(
        timeout: const Duration(milliseconds: 5),
      ),
    );
    final result = await classifier.classify('text', topics, feature: feature);
    expect(result.isFailure, isTrue);
    expect(result.data, isNull);
  });

  test('descriptor is the one source of endpoint, model and pricing', () {
    final descriptor = JevClassifierDescriptor();
    expect(descriptor.endpoint.toString(), 'https://api.typesafe.ai/v1/systemone');
    expect(descriptor.service, JevClassifierDescriptor.credentialService);
    expect(descriptor.model, TokenPricingConfig.jevModel);
    expect(
      descriptor.pricing(DateTime.utc(2026)).inputCostPerToken,
      closeTo(0.021 / 1000000, 1e-12),
    );
    // The usage meter resolves the same price through the shared
    // model->pricing lookup, with no classifier-specific branch.
    expect(
      TokenPricingConfig.pricingFor(descriptor.model, DateTime.utc(2026)),
      isNotNull,
    );
  });

  test('no key or too many options sends no data', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return answer();
    });
    for (final key in ['', 'key']) {
      final classifier = JevDocumentService(
        key: ApiCredential(key),
        client: client,
      );
      await classifier.classify(
        'text',
        key.isEmpty ? topics : List.generate(255, (i) => 'option$i'),
        feature: feature,
      );
    }
    expect(calls, 0);
  });
}
