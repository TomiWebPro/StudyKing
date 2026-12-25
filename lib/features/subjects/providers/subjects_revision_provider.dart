import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Counts the changes made to the stored subjects.
///
/// Every tab stays alive and keeps the subjects it has read. Whoever adds,
/// edits or removes a subject raises this number, and every tab that shows
/// subjects reads them again.
final subjectsRevisionProvider = StateProvider<int>((ref) => 0);