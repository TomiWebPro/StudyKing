import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/widgets/sheet_header.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/responsive.dart';

class SubjectSelectionSheet extends StatelessWidget {
  final String? title;
  final List<Subject> subjects;
  final void Function(Subject) onSubjectSelected;
  final String? Function(Subject)? subtitleBuilder;
  final Widget? Function(Subject)? trailingBuilder;

  const SubjectSelectionSheet({
    super.key,
    this.title,
    required this.subjects,
    required this.onSubjectSelected,
    this.subtitleBuilder,
    this.trailingBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      child: SingleChildScrollView(
        padding: ResponsiveUtils.sheetPadding(context, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SheetHeader(title: title ?? l10n.selectSubject),
            const SizedBox(height: 4),
            ...subjects.map((subject) {
              final subtitle = subtitleBuilder?.call(subject) ?? subject.code;
              void select() {
                Navigator.pop(context);
                onSubjectSelected(subject);
              }

              return Semantics(
                button: true,
                excludeSemantics: true,
                onTap: select,
                label: title == null
                    ? '${l10n.selectSubject} ${subject.name}'
                    : [subject.name, ?subtitle].join(', '),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: RowLeading.avatar(
                    backgroundColor: ColorUtils.getSubjectColor(
                      context,
                      subject.name,
                    ).withValues(alpha: 0.1),
                    child: Icon(
                      Icons.school,
                      color: ColorUtils.getSubjectColor(context, subject.name),
                    ),
                  ),
                  title: Text(subject.name),
                  subtitle: subtitle != null ? Text(subtitle) : null,
                  trailing: trailingBuilder?.call(subject),
                  onTap: select,
                ),
              );
            }),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  static Future<void> show(
    BuildContext context, {
    required List<Subject> subjects,
    required void Function(Subject) onSubjectSelected,
    String? Function(Subject)? subtitleBuilder,
    Widget? Function(Subject)? trailingBuilder,
  }) {
    return showModalBottomSheet(
      context: context,
      shape: AppTheme.bottomSheetShape,
      builder: (_) => SubjectSelectionSheet(
        subjects: subjects,
        onSubjectSelected: onSubjectSelected,
        subtitleBuilder: subtitleBuilder,
        trailingBuilder: trailingBuilder,
      ),
    );
  }
}
