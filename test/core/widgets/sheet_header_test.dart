import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/sheet_header.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../helpers/visual_goldens.dart';

void main() {
  testWidgets('a long title wraps beside a full-size close button', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    const title = 'Weak areas in all of the subjects of this term';
    for (final locale in visualLocales) {
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          visualApp(
            const SheetHeader(title: title),
            locale,
            ThemeMode.light,
            scale,
          ),
        );
        await tester.pumpAndSettle();
        final close = tester.getRect(
          find.byTooltip(lookupAppLocalizations(locale).close),
        );
        expect(close.width, greaterThanOrEqualTo(48));
        expect(close.height, greaterThanOrEqualTo(48));
        expect(
          tester.getRect(find.text(title)).right,
          lessThanOrEqualTo(close.left),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });
}
