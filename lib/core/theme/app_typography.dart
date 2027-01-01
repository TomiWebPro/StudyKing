import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

/// Body, label, title and strong emphasis, in increasing order of weight.
/// Use the surrounding text theme for size, line height and color.
abstract final class AppWeight {
  static const regular = FontWeight.w400;
  static const medium = FontWeight.w500;
  static const title = FontWeight.w600;
  static const emphasis = FontWeight.w700;
}
