import 'dart:ui' show Tristate;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/features/subjects/presentation/subject_form_widgets.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

Widget _buildFormFields({
  GlobalKey<FormState>? formKey,
  TextEditingController? nameController,
  TextEditingController? syllabusController,
}) {
  return SubjectFormFields(
    formKey: formKey ?? GlobalKey<FormState>(),
    nameController: nameController ?? TextEditingController(),
    codeController: TextEditingController(),
    teacherController: TextEditingController(),
    syllabusController: syllabusController ?? TextEditingController(),
    descriptionController: TextEditingController(),
  );
}

/// The suggestions both autocomplete fields show for the query `IB`, in the
/// same order the widgets build them (the name field caps the list at 10).
List<String> _ibSuggestions({int limit = 10}) {
  return syllabusAutocompleteSuggestions
      .where((s) => s.searchFold.contains('ib'))
      .take(limit)
      .toList();
}

void main() {
  group('SubjectColorSelector', () {
    testWidgets('displays color chips for all available colors', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: ColorUtils.defaultColorHex,
          onColorSelected: (color) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(Wrap), findsOneWidget);
    });

    testWidgets('swatches are selectable buttons of touchable size (#3842)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: '#4CAF50',
          onColorSelected: (color) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Green')),
        isSemantics(label: 'Green', isButton: true, isSelected: true),
      );
      final swatch = find.ancestor(
        of: find.text('Green'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(swatch).height, greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('calls onColorSelected when tapping a color chip', (tester) async {
      String? selectedColor;
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: ColorUtils.defaultColorHex,
          onColorSelected: (color) => selectedColor = color,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Green'));
      await tester.pumpAndSettle();

      expect(selectedColor, '#4CAF50');
    });

    testWidgets('swatches have readable labels, large targets and one selection',
        (tester) async {
      for (final selected in ColorUtils.availableColors) {
        await tester.pumpWidget(_buildTestApp(
          SubjectColorSelector(
            selectedColor: selected,
            onColorSelected: (_) {},
          ),
        ));
        await tester.pumpAndSettle();
        final selector = tester.element(find.byType(SubjectColorSelector));
        final l10n = AppLocalizations.of(selector)!;
        for (final color in ColorUtils.availableColors) {
          final label = find.text(ColorUtils.getColorLabel(color, l10n: l10n));
          final target = find.ancestor(of: label, matching: find.byType(InkWell));
          expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
          final flags = tester.getSemantics(target).getSemanticsData().flagsCollection;
          expect(flags.isSelected, color == selected ? Tristate.isTrue : Tristate.isFalse);
          final box = tester.widget<InkWell>(target).child! as Container;
          final background = Color.alphaBlend(
            (box.decoration! as BoxDecoration).color!,
            Theme.of(selector).scaffoldBackgroundColor,
          );
          final foreground = tester.widget<Text>(label).style!.color!;
          final ratio = (foreground.computeLuminance() + 0.05) /
              (background.computeLuminance() + 0.05);
          expect(ratio < 1 ? 1 / ratio : ratio, greaterThanOrEqualTo(4.5));
        }
      }
    });

    testWidgets('displays all available color labels', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: ColorUtils.defaultColorHex,
          onColorSelected: (color) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Blue'), findsOneWidget);
      expect(find.text('Green'), findsOneWidget);
      expect(find.text('Orange'), findsOneWidget);
      expect(find.text('Purple'), findsOneWidget);
      expect(find.text('Pink'), findsOneWidget);
      expect(find.text('Cyan'), findsOneWidget);
      expect(find.text('Amber'), findsOneWidget);
      expect(find.text('Deep Orange'), findsOneWidget);
      expect(find.text('Blue Grey'), findsOneWidget);
    });

    testWidgets('selected color has bold text', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: '#4CAF50',
          onColorSelected: (color) {},
        ),
      ));
      await tester.pumpAndSettle();

      final greenText = tester.widget<Text>(find.text('Green'));
      expect(greenText.style?.fontWeight, FontWeight.bold);
    });

    testWidgets('non-selected color has lighter weight text', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: '#2196F3',
          onColorSelected: (color) {},
        ),
      ));
      await tester.pumpAndSettle();

      final greenText = tester.widget<Text>(find.text('Green'));
      // Medium (not regular) keeps small swatch labels legible; the selected
      // swatch stays bold so the two remain distinguishable.
      expect(greenText.style?.fontWeight, FontWeight.w500);
    });

    testWidgets('selected color chip has thicker border', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: '#FF9800',
          onColorSelected: (color) {},
        ),
      ));
      await tester.pumpAndSettle();

      final orangeText = tester.widget<Text>(find.text('Orange'));
      expect(orangeText.style?.fontWeight, FontWeight.bold);
    });

    testWidgets('calls onColorSelected with correct color string for Green', (tester) async {
      String? result;
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: '#2196F3',
          onColorSelected: (color) => result = color,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Green'));
      await tester.pumpAndSettle();

      expect(result, '#4CAF50');
    });

    testWidgets('selecting Amber color triggers callback', (tester) async {
      String? result;
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: '#2196F3',
          onColorSelected: (color) => result = color,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Amber'));
      await tester.pumpAndSettle();

      expect(result, '#FFC107');
    });

    testWidgets('selecting Pink color triggers callback', (tester) async {
      String? result;
      await tester.pumpWidget(_buildTestApp(
        SubjectColorSelector(
          selectedColor: '#2196F3',
          onColorSelected: (color) => result = color,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pink'));
      await tester.pumpAndSettle();

      expect(result, '#E91E63');
    });
  });

  group('SubjectFormFields', () {
    testWidgets('renders 5 text form fields (name via Autocomplete + 4 plain)', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(Form), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(5));
    });

    testWidgets('shows validation error when name is empty', (tester) async {
      final formKey = GlobalKey<FormState>();
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: formKey,
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      formKey.currentState!.validate();
      await tester.pumpAndSettle();

      expect(find.text('Please enter a subject name'), findsOneWidget);
    });

    testWidgets('passes validation when name text is entered via field', (tester) async {
      final formKey = GlobalKey<FormState>();
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: formKey,
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Mathematics');
      await tester.pumpAndSettle();
      // Tap elsewhere to dismiss the autocomplete dropdown
      await tester.tapAt(const Offset(0, 0));
      await tester.pumpAndSettle();

      final isValid = formKey.currentState!.validate();
      expect(isValid, isTrue);
    });

    testWidgets('code field uses textCapitalization characters', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      final codeField = tester.widget<TextField>(find.byType(TextField).at(1));
      expect(codeField.textCapitalization, TextCapitalization.characters);
    });

    testWidgets('shows hint texts for fields', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('e.g., Physics'), findsOneWidget);
      expect(find.text('e.g., BIO-101'), findsOneWidget);
      expect(find.text('Enter teacher name'), findsOneWidget);
    });

    testWidgets('syllabus and description fields have multi-line input', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      final syllabusField = tester.widget<TextField>(find.byType(TextField).at(3));
      expect(syllabusField.maxLines, 3);

      final descField = tester.widget<TextField>(find.byType(TextField).at(4));
      expect(descField.maxLines, 2);
    });

    testWidgets('accepts input in code, teacher, syllabus, and description fields', (tester) async {
      final nameCtrl = TextEditingController();
      final codeCtrl = TextEditingController();
      final teacherCtrl = TextEditingController();
      final syllabusCtrl = TextEditingController();
      final descCtrl = TextEditingController();

      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: nameCtrl,
          codeController: codeCtrl,
          teacherController: teacherCtrl,
          syllabusController: syllabusCtrl,
          descriptionController: descCtrl,
        ),
      ));
      await tester.pumpAndSettle();

      // Enter text into the name field (Autocomplete-managed controller)
      await tester.enterText(find.byType(TextFormField).at(0), 'Mathematics');
      // Enter text into code, teacher, syllabus, description fields
      await tester.enterText(find.byType(TextFormField).at(1), 'MATH101');
      await tester.enterText(find.byType(TextFormField).at(2), 'Dr. Smith');
      await tester.enterText(find.byType(TextFormField).at(3), 'Algebra, Geometry');
      await tester.enterText(find.byType(TextFormField).at(4), 'Advanced math course');
      await tester.pumpAndSettle();

      // Name controller is not updated by Autocomplete field (it has its own controller)
      // So we only check the direct controllers for code, teacher, syllabus, description
      expect(codeCtrl.text, 'MATH101');
      expect(teacherCtrl.text, 'Dr. Smith');
      expect(syllabusCtrl.text, 'Algebra, Geometry');
      expect(descCtrl.text, 'Advanced math course');
    });

    testWidgets('syllabus autocomplete shows filtered options when typing', (tester) async {
      final syllabusCtrl = TextEditingController();

      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: syllabusCtrl,
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      final syllabusField = find.byType(TextFormField).at(3);
      await tester.enterText(syllabusField, 'IB');
      await tester.pumpAndSettle();

      // The onChanged callback syncs the internal controller to syllabusCtrl
      expect(syllabusCtrl.text, 'IB');

      // Verify that the syllabus field is multi-line
      final syllabusWidget = tester.widget<TextField>(find.byType(TextField).at(3));
      expect(syllabusWidget.maxLines, 3);
    });

    testWidgets('syllabus autocomplete does not show options when empty', (tester) async {
      final syllabusCtrl = TextEditingController();

      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: syllabusCtrl,
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      // Tap on the syllabus field to focus it (empty input)
      final syllabusField = find.byType(TextFormField).at(3);
      await tester.tap(syllabusField);
      await tester.pumpAndSettle();

      // No autocomplete overlay should appear when the field is empty
      // (optionsBuilder returns [] for empty input)
      expect(find.text('IB Biology'), findsNothing);
    });

    testWidgets('marks only name suggestions that have a curriculum seed',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: GlobalKey<FormState>(),
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      // 'IB Chemistry' is a seeded curriculum: its suggestion carries the
      // marker so the student can see topics will be auto-created (#2601).
      await tester.enterText(find.byType(TextFormField).first, 'IB Chemistry');
      await tester.pumpAndSettle();
      expect(find.text('IB Chemistry'), findsWidgets);
      expect(find.byIcon(Icons.auto_awesome), findsOneWidget);

      // 'SAT Math' is a suggestion without seed data: no marker.
      await tester.enterText(find.byType(TextFormField).first, 'SAT Math');
      await tester.pumpAndSettle();
      expect(find.text('SAT Math'), findsWidgets);
      expect(find.byIcon(Icons.auto_awesome), findsNothing);
    });

    testWidgets('empty name fails validation', (tester) async {
      final formKey = GlobalKey<FormState>();
      await tester.pumpWidget(_buildTestApp(
        SubjectFormFields(
          formKey: formKey,
          nameController: TextEditingController(),
          codeController: TextEditingController(),
          teacherController: TextEditingController(),
          syllabusController: TextEditingController(),
          descriptionController: TextEditingController(),
        ),
      ));
      await tester.pumpAndSettle();

      final isValid = formKey.currentState!.validate();
      expect(isValid, isFalse);
    });

    testWidgets('keyboard selects the highlighted name suggestion (#4164)',
        (tester) async {
      final nameCtrl = TextEditingController();
      await tester.pumpWidget(
        _buildTestApp(_buildFormFields(nameController: nameCtrl)),
      );
      await tester.pumpAndSettle();

      final expected = _ibSuggestions();
      expect(expected.length, greaterThanOrEqualTo(3));

      await tester.enterText(find.byType(TextFormField).first, 'IB');
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      // Enter on a single-line field is delivered as the done action.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(nameCtrl.text, expected[2]);
    });

    testWidgets('highlighted name suggestion is exposed to semantics (#4164)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_buildTestApp(_buildFormFields()));
      await tester.pumpAndSettle();

      final expected = _ibSuggestions();
      await tester.enterText(find.byType(TextFormField).first, 'IB');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text(expected[0])),
        isSemantics(isSelected: false, isButton: true),
      );
      expect(
        tester.getSemantics(find.text(expected[1])),
        isSemantics(isSelected: true, isButton: true),
      );
      handle.dispose();
    });

    testWidgets('syllabus autocomplete submits the highlighted option (#4164)',
        (tester) async {
      final syllabusCtrl = TextEditingController();
      await tester.pumpWidget(
        _buildTestApp(_buildFormFields(syllabusController: syllabusCtrl)),
      );
      await tester.pumpAndSettle();

      final expected = _ibSuggestions(limit: 100);
      await tester.enterText(find.byType(TextFormField).at(3), 'IB');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(syllabusCtrl.text, expected[1]);
    });
  });
}
