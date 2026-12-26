import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/status_icon.dart';

/// Pure colour-role mapping tests for [StatusIcon] (no widgets pumped).
void main() {
  group('StatusIcon colour roles', () {
    test('each tone maps to its documented ColorScheme role', () {
      final colors = AppTheme.lightTheme().colorScheme;
      expect(StatusIcon.colorFor(StatusTone.positive, colors), colors.primary);
      expect(StatusIcon.colorFor(StatusTone.warning, colors), colors.tertiary);
      expect(StatusIcon.colorFor(StatusTone.negative, colors), colors.error);
      expect(
        StatusIcon.colorFor(StatusTone.neutral, colors),
        colors.onSurfaceVariant,
      );
    });

    test('tones resolve to distinct colours', () {
      final colors = AppTheme.lightTheme().colorScheme;
      final resolved = StatusTone.values
          .map((tone) => StatusIcon.colorFor(tone, colors))
          .toSet();
      expect(resolved, hasLength(StatusTone.values.length));
    });
  });
}
