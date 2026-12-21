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
