import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/room_behind.dart';

void main() {
  for (final (name, theme, expected) in [
    ('standard', AppTheme.lightTheme(), false),
    ('1999', AppTheme.archive1999Theme(brightness: Brightness.light), true),
    ('2077', AppTheme.city2077Theme(brightness: Brightness.dark), true),
  ]) {
    testWidgets('the $name interface has ${expected ? 'a' : 'no'} room', (
      tester,
    ) async {
      late bool found;
      await tester.pumpWidget(
        Theme(
          data: theme,
          child: Builder(
            builder: (context) {
              found = hasRoomBehind(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(found, expected);
    });
  }
}
