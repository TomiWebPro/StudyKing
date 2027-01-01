import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/safe_dropdown.dart';

DropdownMenuItem<String> _item(String value) =>
    DropdownMenuItem<String>(value: value, child: Text(value));

void main() {
  group('safeDropdown', () {
    test('keeps a current value that still exists', () {
      final result = safeDropdown<String>(
        items: [_item('a'), _item('b')],
        current: 'b',
      );

      expect(result.value, 'b');
      expect(result.items.map((i) => i.value), ['a', 'b']);
    });

    test('drops a stale current value to the fallback', () {
      final result = safeDropdown<String>(
        items: [_item('a'), _item('b')],
        current: 'deleted',
        fallback: 'a',
      );

      expect(result.value, 'a');
    });

    test('drops a stale current value to null without a fallback', () {
      final result = safeDropdown<String>(
        items: [_item('a')],
        current: 'deleted',
      );

      expect(result.value, isNull);
    });

    test('ignores a fallback that is not an item', () {
      final result = safeDropdown<String>(
        items: [_item('a')],
        current: 'deleted',
        fallback: 'also-deleted',
      );

      expect(result.value, isNull);
    });

    test('returns null for an empty item list', () {
      final result = safeDropdown<String>(
        items: const [],
        current: 'a',
        fallback: 'a',
      );

      expect(result.value, isNull);
      expect(result.items, isEmpty);
    });

    test('removes duplicate item values keeping the first', () {
      final first = _item('a');
      final result = safeDropdown<String>(
        items: [first, _item('b'), _item('a')],
        current: 'a',
      );

      expect(result.items, hasLength(2));
      expect(result.items.first, same(first));
      expect(result.value, 'a');
    });

    test(
      'treats the empty string as an ordinary value only when item-backed',
      () {
        final withNone = safeDropdown<String>(
          items: [_item(''), _item('a')],
          current: '',
        );
        expect(withNone.value, '');

        final withoutNone = safeDropdown<String>(
          items: [_item('a')],
          current: '',
        );
        expect(withoutNone.value, isNull);
      },
    );

    test('never invents the empty string for a null current value', () {
      final result = safeDropdown<String>(
        items: [_item(''), _item('a')],
        current: null,
      );

      expect(result.value, isNull);
    });

    test('uses the fallback when current is null', () {
      final result = safeDropdown<String>(
        items: [_item('a'), _item('b')],
        current: null,
        fallback: 'b',
      );

      expect(result.value, 'b');
    });

    test('keeps null-valued items untouched', () {
      final nullItem = const DropdownMenuItem<String>(child: Text('hint'));
      final result = safeDropdown<String>(
        items: [nullItem, _item('a')],
        current: null,
      );

      expect(result.items.first, same(nullItem));
      expect(result.items, hasLength(2));
    });
  });
}
