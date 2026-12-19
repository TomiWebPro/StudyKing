import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Resolves the semantics of the Slider matched by [finder].
///
/// A [Slider] is its own semantic boundary, so a wrapping `Semantics` label
/// lives on the parent node while the slider role and actions stay on the
/// slider's child node. Returns both so tests can assert the accessible name
/// and the adjustable action.
({SemanticsNode outer, SemanticsNode slider}) sliderSemantics(
  WidgetTester tester,
  Finder finder,
) {
  final outer = tester.getSemantics(finder);
  SemanticsNode? slider;
  outer.visitChildren((SemanticsNode child) {
    if (child.getSemanticsData().flagsCollection.isSlider) {
      slider = child;
    }
    return true;
  });
  return (outer: outer, slider: slider ?? outer);
}
