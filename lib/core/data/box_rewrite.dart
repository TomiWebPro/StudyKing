import 'package:hive/hive.dart';

/// Makes [box] hold exactly [rows]. New values are written first and stale
/// keys removed last, so a process killed mid-save keeps the old rows instead
/// of finding an emptied box.
Future<void> rewriteBox(Box<dynamic> box, Map<dynamic, dynamic> rows) async {
  for (final entry in rows.entries) {
    await box.put(entry.key, entry.value);
  }
  for (final key in box.keys.toList()) {
    if (!rows.containsKey(key)) await box.delete(key);
  }
}