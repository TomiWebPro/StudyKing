import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/widgets/topic_dropdown.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('a stale topic is reset when the subject changes', (
    tester,
  ) async {
    final topic = Topic(
      id: 'one',
      subjectId: 'math',
      title: 'Algebra',
      description: '',
      syllabusText: '',
    );
    Widget build(String subject) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: TopicDropdown(
          topics: [topic, topic],
          subjectId: subject,
          topicId: topic.id,
          onChanged: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(build('math'));
    await tester.pumpAndSettle();
    expect(find.text('Algebra'), findsOneWidget);
    await tester.pumpWidget(build('art'));
    await tester.pumpAndSettle();
    expect(find.text('None'), findsOneWidget);
    expect(find.text('Algebra'), findsNothing);
    expect(TopicDropdown.validId([topic], 'art', topic.id), '');
  });
}
