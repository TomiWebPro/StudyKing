import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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

  testWidgets('a long topic title is ellipsized, never overflowing the field', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const longTitle = 'Applications of Linear Algebra in Quantum Mechanics';
    final topic = Topic(
      id: 'long',
      subjectId: 'math',
      title: longTitle,
      description: '',
      syllabusText: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2.0)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            // The inner width of a 375dp dialog.
            child: SizedBox(
              width: 295,
              child: TopicDropdown(
                topics: [topic],
                subjectId: 'math',
                topicId: topic.id,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final exceptions = <Object>[];
    Object? exception;
    while (true) {
      exception = tester.takeException();
      if (exception == null) break;
      exceptions.add(exception);
    }
    expect(exceptions, isEmpty, reason: 'dropdown overflowed at 2.0x');

    final titleTexts = tester.widgetList<Text>(find.text(longTitle));
    expect(titleTexts, isNotEmpty);
    expect(
      titleTexts.every(
        (text) => text.maxLines == 1 && text.overflow == TextOverflow.ellipsis,
      ),
      isTrue,
      reason: 'the selected label must stay one ellipsized line',
    );
  });
}
