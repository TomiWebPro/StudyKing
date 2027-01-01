import 'package:material_ui/material_ui.dart' hide LoadingIndicator;

class AppRadius {
  AppRadius._();

  /// Chart marks and heatmap cells.
  static const double mark = 3;
  static const double xs = 6;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 28;

  /// Draws every token radius as a square corner.
  ///
  /// Set by the app root while the experimental 1999 interface is active.
  /// The token values stay constant, so layout maths that reads them is not
  /// affected; only the shapes below change.
  static bool squareCorners = false;

  /// [radius], or zero while [squareCorners] is on.
  static double resolve(double radius) => squareCorners ? 0 : radius;

  static BorderRadius get circularXs => BorderRadius.circular(resolve(xs));
  static BorderRadius get circularSm => BorderRadius.circular(resolve(sm));
  static BorderRadius get circularMd => BorderRadius.circular(resolve(md));
  static BorderRadius get circularLg => BorderRadius.circular(resolve(lg));
  static BorderRadius get circularXl => BorderRadius.circular(resolve(xl));

  static RoundedRectangleBorder get roundedSm => RoundedRectangleBorder(
    borderRadius: circularSm,
  );
  static RoundedRectangleBorder get roundedMd => RoundedRectangleBorder(
    borderRadius: circularMd,
  );
  static RoundedRectangleBorder get roundedLg => RoundedRectangleBorder(
    borderRadius: circularLg,
  );
}


