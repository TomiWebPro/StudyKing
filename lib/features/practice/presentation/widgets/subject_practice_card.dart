import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/widgets/focus_ring.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/responsive.dart';

class SubjectPracticeCard extends StatelessWidget {
  final Subject subject;
  final int dueCount;

  /// There is something to practise at all.
  final bool hasQuestions;
  final VoidCallback onTap;

  const SubjectPracticeCard({
    super.key,
    required this.subject,
    this.dueCount = 0,
    this.hasQuestions = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final color = ColorUtils.stringToColor(subject.color);
    return Semantics(
      button: true,
      label: subject.name,
      child: Card(
        margin: EdgeInsets.only(
          bottom: ResponsiveUtils.verticalSpacing(context),
        ),
        child: FocusRing(
          borderRadius: AppRadius.circularMd,
          child: InkWell(
            focusColor: Colors.transparent,
            onTap: onTap,
            borderRadius: AppRadius.circularMd,
          child: Padding(
            padding: ResponsiveUtils.cardPadding(context),
            child: Row(
              children: [
                RowLeading.tile(context, subject.icon, color),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subject.name,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: AppWeight.title),
                      ),
                      if (subject.code != null)
                        Text(
                          subject.code ?? '',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      SizedBox(
                        height: ResponsiveUtils.verticalSpacing(context),
                      ),
                      Row(
                        children: [
                          Icon(
                            Icons.quiz_outlined,
                            size: AppIconSize.small,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              dueCount > 0
                                  ? l10n.dueQuestionsCount(dueCount)
                                  : hasQuestions
                                  ? l10n.practiceAvailable
                                  : l10n.noQuestions,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                DirectionalChevron(
                  color: Theme.of(context).colorScheme.primary,
                  size: AppIconSize.action,
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}
