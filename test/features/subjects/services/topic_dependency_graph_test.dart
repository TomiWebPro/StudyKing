import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/subjects/services/topic_dependency_graph.dart';

void main() {
  group('TopicDependencyGraph', () {
    test('dependenciesOf follows prerequisite edges transitively', () {
      final graph = TopicDependencyGraph([
        TopicDependency(topicId: 'c', prerequisites: ['b']),
        TopicDependency(topicId: 'b', prerequisites: ['a']),
      ]);

      expect(graph.dependenciesOf('c'), {'b', 'a'});
      expect(graph.dependenciesOf('b'), {'a'});
      expect(graph.dependenciesOf('a'), isEmpty);
    });

    test('dependenciesOf treats downstreamTopics as the mirrored edge', () {
      // b.downstreamTopics = [c] means "c depends on b".
      final graph = TopicDependencyGraph([
        TopicDependency(topicId: 'b', downstreamTopics: ['c']),
        TopicDependency(topicId: 'c', prerequisites: ['a']),
      ]);

      expect(graph.dependenciesOf('c'), {'b', 'a'});
    });

    test('a direct dependent is not offered as a prerequisite', () {
      // b already depends on a, so a cannot depend on b.
      final graph = TopicDependencyGraph([
        TopicDependency(topicId: 'b', prerequisites: ['a']),
      ]);

      expect(graph.cycleClosingPrerequisites('a', ['b', 'c']), {'b'});
    });

    test('an indirect dependent is not offered as a prerequisite', () {
      // c -> b -> a: adding a -> c would close a cycle.
      final graph = TopicDependencyGraph([
        TopicDependency(topicId: 'c', prerequisites: ['b']),
        TopicDependency(topicId: 'b', prerequisites: ['a']),
      ]);

      expect(graph.cycleClosingPrerequisites('a', ['c']), {'c'});
      // b is also a dependent of a, so it is excluded too.
      expect(graph.cycleClosingPrerequisites('a', ['b', 'c', 'd']),
          {'b', 'c'});
    });

    test('an unrelated topic stays available', () {
      final graph = TopicDependencyGraph([
        TopicDependency(topicId: 'b', prerequisites: ['a']),
      ]);

      expect(graph.cycleClosingPrerequisites('a', ['c']), isEmpty);
      // The edited topic itself is always excluded.
      expect(graph.cycleClosingPrerequisites('a', ['a']), {'a'});
    });

    test('a legacy mirrored cycle is detected from either side', () {
      final graph = TopicDependencyGraph([
        TopicDependency(topicId: 'a', prerequisites: ['b']),
        TopicDependency(topicId: 'b', prerequisites: ['a']),
      ]);

      expect(graph.cycleClosingPrerequisites('a', ['b']), {'b'});
      expect(graph.cycleClosingPrerequisites('b', ['a']), {'a'});
    });

    test('empty dependency list leaves every candidate available', () {
      final graph = TopicDependencyGraph(const []);

      expect(graph.dependenciesOf('a'), isEmpty);
      expect(graph.cycleClosingPrerequisites('a', ['b', 'c']), isEmpty);
    });
  });
}
