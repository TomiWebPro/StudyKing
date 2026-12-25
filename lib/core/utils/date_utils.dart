import 'package:intl/intl.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';

String localizedDateTime(
  DateTime dt,
  String localeName, {
  String? unknownLabel,
}) {
  // Restored records with a missing persisted timestamp carry the shared
  // epoch sentinel - render an unknown label, never a 1970 date.
  if (DateTimeCodec.isUnknown(dt)) return unknownLabel ?? 'Unknown';
  return DateFormat.yMd(localeName).add_jm().format(dt.toLocal());
}

/// The item with the greatest [at] timestamp, or null when [items] is empty.
///
/// Multi-row stores (tutor sessions, adherence samples) are written several
/// times per day and box reads are insertion-ordered, so `.first` is "oldest
/// written", not "latest". Readers that need one representative row must use
/// this helper instead of a bare `.first`; on equal timestamps the later item
/// in [items] wins, matching the "later write overwrites" rule.
T? newestBy<T>(Iterable<T> items, {required DateTime Function(T) at}) {
  T? newest;
  for (final item in items) {
    if (newest == null || !at(newest).isAfter(at(item))) newest = item;
  }
  return newest;
}
