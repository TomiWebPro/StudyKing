import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// The accessible name and adjustment actions must share one node.
SemanticsNode sliderSemantics(WidgetTester tester, Finder finder) {
  final node = tester.getSemantics(finder);
  expect(node.getSemanticsData().flagsCollection.isSlider, isTrue);
  return node;
}
