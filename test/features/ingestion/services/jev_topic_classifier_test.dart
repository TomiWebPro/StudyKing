import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/secure_api_key_service.dart';
import 'package:studyking/features/ingestion/services/jev_topic_classifier.dart';

void main() {
  const topics = ['Biología', 'Physics'];
  const feature = 'pdf_ingestion';
  http.Response answer({
    String choice = 't0',
    double confidence = .90,
    Map<String, double> scores = const {'t0': .88, 't1': .07, 'none': .05},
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
      final classifier = JevTopicClassifier(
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
      expect(body['questions']['topic']['criteria'], contains('none'));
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
        answer(choice: 'none', scores: {'t0': 0, 't1': 0, 'none': 1}),
        answer(choice: 'Biología'),
        answer(confidence: 1.1),
        answer(scores: {'t0': .1, 't1': .8, 'none': .1}),
        answer(scores: {'t0': .99}),
        http.Response('broken', 200),
        http.Response('{}', 200),
        http.Response('busy', 429),
        http.Response('denied', 401),
      ]) {
        final classifier = JevTopicClassifier(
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
    final classifier = JevTopicClassifier(
      key: const ApiCredential('key'),
      client: MockClient((_) => Completer<http.Response>().future),
      timeout: const Duration(milliseconds: 5),
    );
    final result = await classifier.classify('text', topics, feature: feature);
    expect(result.isFailure, isTrue);
    expect(result.data, isNull);
  });

  test('no key or too many options sends no data', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return answer();
    });
    for (final key in ['', 'key']) {
      final classifier = JevTopicClassifier(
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
