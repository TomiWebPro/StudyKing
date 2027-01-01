import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Suggestion list for the subject-name autocomplete.
///
/// Entries backed by a curriculum seed get a marker so the student can see
/// which suggestions will auto-create topics. Suggestions without a seed
/// still create a bare subject; the save flow states that explicitly
/// (#2601).
Widget _buildNameOptions(
  BuildContext context,
  AutocompleteOnSelected<String> onSelected,
  Iterable<String> options,
) {
  final l10n = AppLocalizations.of(context)!;
  final colorScheme = Theme.of(context).colorScheme;
  return _AutocompleteOptions(
    options: options,
    onSelected: onSelected,
    trailingBuilder: (context, option) {
      if (findSeedEntry(option) == null) {
        return null;
      }
      return Tooltip(
        message: l10n.curriculumTopicsAvailable,
        child: Icon(
          Icons.auto_awesome,
          size: 16,
          color: colorScheme.primary,
          semanticLabel: l10n.curriculumTopicsAvailable,
        ),
      );
    },
  );
}

/// Keyboard-aware suggestion list shared by both autocomplete fields.
///
/// The framework owns the highlighted index ([AutocompleteHighlightedOption])
/// and routes ArrowUp/ArrowDown to it, but a custom options view still has to
/// draw the highlight, expose it to semantics and keep it scrolled into view -
/// otherwise a keyboard-only student can open the list but never see or pick
/// an entry (#4164).
class _AutocompleteOptions extends StatefulWidget {
  const _AutocompleteOptions({
    required this.options,
    required this.onSelected,
    this.trailingBuilder,
  });

  final Iterable<String> options;
  final AutocompleteOnSelected<String> onSelected;
  final Widget? Function(BuildContext context, String option)? trailingBuilder;

  @override
  State<_AutocompleteOptions> createState() => _AutocompleteOptionsState();
}

class _AutocompleteOptionsState extends State<_AutocompleteOptions> {
  final ScrollController _scrollController = ScrollController();

  int _highlightedIndex = 0;
  double _rowHeight = 48.0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Reveals the highlighted row with the minimal scroll, like
  /// [Scrollable.ensureVisible]. Rows have a fixed extent, so the target
  /// offset is known even when the row is still outside the lazy viewport.
  void _revealHighlightedOption() {
    if (!_scrollController.hasClients) {
      return;
    }
    final ScrollPosition position = _scrollController.position;
    final double itemStart = _highlightedIndex * _rowHeight;
    final double itemEnd = itemStart + _rowHeight;
    final double? target;
    if (itemStart < position.pixels) {
      target = itemStart;
    } else if (itemEnd > position.pixels + position.viewportDimension) {
      target = itemEnd - position.viewportDimension;
    } else {
      target = null;
    }
    if (target == null) {
      return;
    }
    unawaited(_scrollController.animateTo(
      target.clamp(0.0, position.maxScrollExtent).toDouble(),
      duration: const Duration(milliseconds: 100),
      curve: Curves.easeOut,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final highlightedIndex = AutocompleteHighlightedOption.of(context);
    if (highlightedIndex != _highlightedIndex) {
      _highlightedIndex = highlightedIndex;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealHighlightedOption(),
      );
    }
    // Keep the fixed row extent above the 48 px touch target and large enough
    // for the scaled option text, so large-text users never overflow a row.
    _rowHeight = math.max(
      48.0,
      MediaQuery.textScalerOf(context).scale(20.0) + 24.0,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final options = widget.options.toList(growable: false);
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4.0,
        borderRadius: AppRadius.circularMd,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 250.0),
          child: ListView.builder(
            controller: _scrollController,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const ClampingScrollPhysics(),
            itemCount: options.length,
            itemExtent: _rowHeight,
            itemBuilder: (context, index) {
              final option = options[index];
              final isHighlighted = index == highlightedIndex;
              final trailing = widget.trailingBuilder?.call(context, option);
              return Semantics(
                button: true,
                selected: isHighlighted,
                child: InkWell(
                  onTap: () => widget.onSelected(option),
                  child: Container(
                    color: isHighlighted
                        ? colorScheme.primaryContainer
                        : Colors.transparent,
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            option,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (trailing != null) ...[
                          const SizedBox(width: 8),
                          trailing,
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class SubjectColorSelector extends StatelessWidget {
  final String? selectedColor;
  final ValueChanged<String> onColorSelected;

  const SubjectColorSelector({
    super.key,
    required this.selectedColor,
    required this.onColorSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.subjectColor,
          style: TextStyle(fontSize: 16, fontWeight: AppWeight.emphasis),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ColorUtils.availableColors.map((colorString) {
            final isSelected = selectedColor == colorString;
            final dye = ColorUtils.stringToColor(colorString);
            // On the shelf a subject is a book, and this is its cloth.
            final color = archive == null ? dye : R99Spine.clothOf(dye);
            return MergeSemantics(
              child: Semantics(
                button: true,
                selected: isSelected,
                child: InkWell(
                  onTap: () => onColorSelected(colorString),
                  borderRadius: BorderRadius.circular(AppRadius.resolve(20)),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.2),
                      border: Border.all(
                        color: isSelected
                            ? city?.signal ?? color
                            : Theme.of(context).colorScheme.outlineVariant,
                        width: isSelected ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(AppRadius.resolve(20)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          ColorUtils.getColorLabel(colorString, l10n: l10n),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: isSelected
                                ? AppWeight.emphasis
                                : AppWeight.medium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class SubjectFormFields extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController nameController;
  final TextEditingController codeController;
  final TextEditingController teacherController;
  final TextEditingController syllabusController;
  final TextEditingController descriptionController;

  const SubjectFormFields({
    super.key,
    required this.formKey,
    required this.nameController,
    required this.codeController,
    required this.teacherController,
    required this.syllabusController,
    required this.descriptionController,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Form(
      key: formKey,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      child: ListView(
        shrinkWrap: true,
        physics: const ClampingScrollPhysics(),
        children: [
          Autocomplete<String>(
            optionsBuilder: (TextEditingValue value) {
              final query = value.text.searchFold;
              if (query.isEmpty) return [];
              final matches = syllabusAutocompleteSuggestions.where(
                (s) => s.searchFold.contains(query),
              );

              return matches.take(10);
            },
            optionsViewBuilder: (context, onSelected, options) =>
                _buildNameOptions(context, onSelected, options),
            onSelected: (selection) => nameController.text = selection,
            fieldViewBuilder: (context, controller, focusNode, onSubmit) {
              if (controller.text != nameController.text) {
                controller.text = nameController.text;
                controller.selection = TextSelection.collapsed(offset: controller.text.length);
              }
              return TextFormField(
                controller: controller,
                focusNode: focusNode,
                decoration: InputDecoration(
                  labelText: l10n.subjectName,
                  hintText: l10n.subjectNameHint,
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return l10n.pleaseEnterSubjectName;
                  }
                  return null;
                },
                onChanged: (value) => nameController.text = value,
                onFieldSubmitted: (_) => onSubmit(),
              );
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: codeController,
            decoration: InputDecoration(
              labelText: l10n.subjectCodeOptional,
              hintText: l10n.subjectCodeHint,
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: teacherController,
            decoration: InputDecoration(
              labelText: l10n.teacherOptional,
              hintText: l10n.teacherNameHint,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Autocomplete<String>(
            optionsBuilder: (TextEditingValue value) {
              final query = value.text.searchFold;
              if (query.isEmpty) return [];
              return syllabusAutocompleteSuggestions.where(
                (s) => s.searchFold.contains(query),
              );
            },
            optionsViewBuilder: (context, onSelected, options) {
              return _AutocompleteOptions(
                options: options,
                onSelected: onSelected,
              );
            },
            onSelected: (selection) => syllabusController.text = selection,
            fieldViewBuilder: (context, controller, focusNode, onSubmit) {
              if (controller.text != syllabusController.text) {
                controller.text = syllabusController.text;
                controller.selection = TextSelection.collapsed(offset: controller.text.length);
              }
              return TextFormField(
                controller: controller,
                focusNode: focusNode,
                decoration: InputDecoration(
                  labelText: l10n.syllabusScopeOptional,
                  hintText: l10n.syllabusDescriptionHint,
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                onChanged: (value) => syllabusController.text = value,
                onFieldSubmitted: (_) => onSubmit(),
              );
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: descriptionController,
            decoration: InputDecoration(
              labelText: l10n.descriptionOptional,
              hintText: l10n.descriptionHint,
              border: OutlineInputBorder(),
            ),
            maxLines: 2,
          ),
        ],
      ),
    );
  }
}