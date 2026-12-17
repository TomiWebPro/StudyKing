import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/subjects/services/topic_ordering.dart';

Topic _topic(
  String id, {
  String? parentId,
  int sortOrder = 0,
}) {
  return Topic(
    id: id,
    subjectId: 'sub-1',
    title: id,
    description: '',
    syllabusText: '',
    parentId: parentId,
    sortOrder: sortOrder,
  );
}

/// Applies persisted counter orders (the save path) back onto [topics].
List<Topic> _applyOrders(List<Topic> topics) {
  final orders = TopicOrdering.sortOrdersFor(topics);
  return [for (final t in topics) t.copyWith(sortOrder: orders[t.id]!)];
}

List<String> _ids(List<Topic> topics) => [for (final t in topics) t.id];

void main() {
  group('TopicOrdering.group', () {
    test('never interleaves sibling groups (#2472)', () {
      final topics = [
        _topic('A', sortOrder: 0),
        _topic('A1', parentId: 'A', sortOrder: 0),
        _topic('B', sortOrder: 1),
        _topic('A2', parentId: 'A', sortOrder: 1),
      ];

      final grouped = TopicOrdering.group(topics);

      // The flat sortOrder sort would have produced A, A1, B, A2.
      expect(_ids(grouped), ['A', 'A1', 'A2', 'B']);
    });

    test('orders each sibling group by its persisted sortOrder', () {
      final topics = [
        _topic('root-1', sortOrder: 1),
        _topic('root-2', sortOrder: 0),
        _topic('child-b', parentId: 'root-1', sortOrder: 1),
        _topic('child-a', parentId: 'root-1', sortOrder: 0),
      ];

      expect(
        _ids(TopicOrdering.group(topics)),
        ['root-2', 'root-1', 'child-a', 'child-b'],
      );
    });

    test('keeps the current order when not honouring persisted order', () {
      final topics = [
        _topic('A'),
        _topic('A2', parentId: 'A'),
        _topic('B'),
        _topic('A1', parentId: 'A'),
      ];

      expect(
        _ids(TopicOrdering.group(topics, honourPersistedOrder: false)),
        ['A', 'A2', 'A1', 'B'],
      );
    });

    test('treats a missing parent as a root instead of hiding the topic', () {
      final topics = [
        _topic('child', parentId: 'missing', sortOrder: 1),
        _topic('root', sortOrder: 0),
      ];

      expect(_ids(TopicOrdering.group(topics)), ['root', 'child']);
    });

    test('keeps topics caught in a parent cycle visible', () {
      final topics = [
        _topic('A', parentId: 'B'),
        _topic('B', parentId: 'A'),
      ];

      final grouped = TopicOrdering.group(topics);

      expect(grouped.length, 2);
      expect(_ids(grouped).toSet(), {'A', 'B'});
    });
  });

  group('TopicOrdering.sortOrdersFor', () {
    test('numbers each sibling group independently', () {
      final topics = [
        _topic('A'),
        _topic('A1', parentId: 'A'),
        _topic('A2', parentId: 'A'),
        _topic('B'),
      ];

      expect(TopicOrdering.sortOrdersFor(topics), {
        'A': 0,
        'A1': 0,
        'A2': 1,
        'B': 1,
      });
    });

    test('a cross-group drag round-trips across reload (#2472)', () {
      final loaded = TopicOrdering.group([
        _topic('A'),
        _topic('A1', parentId: 'A'),
        _topic('A2', parentId: 'A'),
        _topic('B'),
      ]);
      expect(_ids(loaded), ['A', 'A1', 'A2', 'B']);

      // Drag B above A in the flat list (the widget then re-groups). A flat
      // sort would reload as B, A1, A, A2 because A1 shares sortOrder 0
      // with B and wins the insertion tie-break.
      final dragged = List<Topic>.of(loaded)
        ..removeAt(3)
        ..insert(0, loaded[3]);
      final regrouped =
          TopicOrdering.group(dragged, honourPersistedOrder: false);
      expect(_ids(regrouped), ['B', 'A', 'A1', 'A2']);

      // Save assigns per-group counters, and a reload reads the same order.
      final persisted = _applyOrders(regrouped);
      expect(
        {
          for (final t in persisted) t.id: t.sortOrder,
        },
        {'B': 0, 'A': 1, 'A1': 0, 'A2': 1},
      );
      expect(_ids(TopicOrdering.group(persisted)), _ids(regrouped));
    });
  });
}
