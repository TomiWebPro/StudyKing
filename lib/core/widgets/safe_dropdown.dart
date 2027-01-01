import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Sentinel contract for StudyKing dropdowns
///
/// `null` is the only "nothing selected" sentinel: it renders the hint and
/// never needs a matching item. An empty string is an ordinary value and must
/// be backed by an explicit item (usually a localized "None" entry); helpers
/// here never convert between `''` and `null`.
///
/// [SafeDropdown.items] is de-duplicated by value (first occurrence wins) and
/// [SafeDropdown.value] is guaranteed to be either `null` or exactly one of
/// those item values, so [DropdownButton]'s "exactly one item with this value"
/// assertion cannot fire for stale, deleted or duplicated ids.
@immutable
class SafeDropdown<T> {
  const SafeDropdown._({required this.value, required this.items});

  /// Value for `value:` / `initialValue:`: `null` or one of [items]' values.
  final T? value;

  /// Items in their original order with duplicate values removed.
  final List<DropdownMenuItem<T>> items;
}

/// Sanitizes a dropdown's [items] and resolves its [current] value.
///
/// Returns [current] when it still exists among the de-duplicated item values,
/// otherwise [fallback] when that exists, otherwise `null`. Items with a
/// `null` value are kept as-is (they never participate in the assertion).
SafeDropdown<T> safeDropdown<T>({
  required Iterable<DropdownMenuItem<T>> items,
  T? current,
  T? fallback,
}) {
  final deduped = <DropdownMenuItem<T>>[];
  final values = <T>{};
  for (final item in items) {
    final value = item.value;
    if (value != null && !values.add(value)) continue;
    deduped.add(item);
  }
  T? resolved;
  if (current != null && values.contains(current)) {
    resolved = current;
  } else if (fallback != null && values.contains(fallback)) {
    resolved = fallback;
  }
  return SafeDropdown<T>._(
    value: resolved,
    items: List<DropdownMenuItem<T>>.unmodifiable(deduped),
  );
}
