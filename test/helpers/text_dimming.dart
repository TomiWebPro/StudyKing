import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

/// Measures the effective opacity applied to every [Text] in the tree and
/// fails if any text is painted through a partial [Opacity]/[AnimatedOpacity].
///
/// `textContrastGuideline` reads a text's declared color and the painted
/// background, so it cannot detect dimming applied by an ancestor opacity
/// layer (both text and background fade together). This assertion covers that
/// blind spot: completed content may dim its decorative icon/check, but never
/// the text itself.
void expectNoDimmedText(WidgetTester tester) {
  final dimmed = <String>[];
  for (final element in find.byType(Text).evaluate()) {
    var opacity = 1.0;
    element.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is Opacity) opacity *= widget.opacity;
      if (widget is AnimatedOpacity) opacity *= widget.opacity;
      return true;
    });
    if (opacity < 1.0) {
      final text = element.widget as Text;
      dimmed.add('"${text.data ?? text.textSpan?.toPlainText()}" at '
          '${opacity.toStringAsFixed(2)} opacity');
    }
  }
  expect(
    dimmed,
    isEmpty,
    reason: 'text must not be dimmed by an ancestor opacity: '
        '${dimmed.join(', ')}',
  );
}
