import 'dart:math' as math;

import '../conversation_phase.dart';
import 'package:flutter/material.dart';
import 'package:studyking/core/utils/study_chart.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/models/learning_preference_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import 'package:studyking/core/constants/llm_defaults.dart' show evaluationPromptTemplate;

class PromptEntry {
  final String systemPrompt;
  final String userPrompt;

  const PromptEntry({
    required this.systemPrompt,
    required this.userPrompt,
  });
}

/// Direction of an explicit student pacing request ("this is too fast" /
/// "can we go faster"). Detected by [ConversationManager] from the student's
/// message and surfaced as a one-turn prompt directive so the tutor honours
/// the request even when [ConversationManager.adaptivePace] is already clamped
/// (agent_must_read.md §28-45 "adapt explanations to student understanding").
enum PaceFeedback { slower, faster }

class ConversationPromptSet {
  static final Logger _logger = const Logger('ConversationPromptSet');

  final int version;
  final String localeName;

  const ConversationPromptSet({this.version = 2, required this.localeName});

  static const ConversationPromptSet defaultTemplates = ConversationPromptSet(localeName: 'en');

  /// Freeze new material this many minutes before the requested class hour
  /// ends so the tutor can consolidate and assign practice instead of being
  /// cut off mid-topic.
  static const int _finalMinutesThreshold = 5;

  /// Never start prioritising earlier than this many minutes remaining, even
  /// for very short classes.
  static const int _wrapUpMinutesFloor = 10;

  /// Fraction of the requested class hour at which the tutor should switch
  /// from normal pacing to prioritising the objective and planned practice.
  static const double _wrapUpFraction = 0.25;

  String _languageInstruction(AppLocalizations l10n) {
    try {
      final instruction = l10n.languageInstruction(localeName);
      return '\n$instruction';
    } catch (e) {
      _logger.w('Failed to get language instruction for locale $localeName', e);
      return '';
    }
  }

  PromptEntry lessonPlan({
    required String subjectId,
    required String topicTitle,
    required int durationMinutes,
  }) {
    final l10n = lookupAppLocalizations(Locale(localeName));
    return PromptEntry(
      systemPrompt: '${l10n.lessonPlanSystemPrompt}${_languageInstruction(l10n)}',
      userPrompt: l10n.lessonPlanUserPrompt(subjectId, topicTitle, durationMinutes),
    );
  }

  PromptEntry tutorMessage({
    required String subjectId,
    required String topicTitle,
    required double adaptivePace,
    required ConversationPhase phase,
    String? scheduledSessionId,
    LearningPreference? learningPreferences,
    String? feedbackContext,
    int confusionCount = 0,
    String? masteryContext,
    String? lessonPlanContext,
    String? studentProfileContext,
    PaceFeedback? paceFeedback,
    int? remainingMinutes,
    int? totalMinutes,
  }) {
    final l10n = lookupAppLocalizations(Locale(localeName));
    final paceContext = switch (adaptivePace) {
      > 1.2 => l10n.acceleratePace,
      < 0.8 => l10n.slowDownPace,
      _ => l10n.maintainPace,
    };
    final timeContext = switch (phase) {
      ConversationPhase.greeting => l10n.greetingContext,
      ConversationPhase.teaching => l10n.teachingContext,
      ConversationPhase.exercise => l10n.exerciseContext,
      ConversationPhase.feedback => l10n.feedbackContext,
      ConversationPhase.adaptiveReview => l10n.adaptiveReviewContext,
      ConversationPhase.closing => l10n.closingContext,
    };
    var systemPrompt = '${l10n.tutorSystemPrompt(subjectId, topicTitle)}\n$studyVisualGuide${_languageInstruction(l10n)}';
    if (scheduledSessionId != null) {
      systemPrompt = '$systemPrompt\n\n${l10n.scheduledLessonSystemContext}';
    }
    if (learningPreferences != null && learningPreferences.methodEffectivenessScores.isNotEmpty) {
      final styleHint = _buildLearningStyleHint(learningPreferences);
      if (styleHint.isNotEmpty) {
        systemPrompt = '$systemPrompt\n\n$styleHint';
      }
    }
    if (feedbackContext != null && feedbackContext.isNotEmpty) {
      systemPrompt = '$systemPrompt\n\n$feedbackContext';
    }
    if (confusionCount >= 2) {
      final confusionDirective = _buildConfusionDirective(confusionCount);
      systemPrompt = '$systemPrompt\n\n$confusionDirective';
    }
    // Explicit pacing feedback ("this is too fast" / "go faster") is the most
    // direct signal of the student's desired pace. It is a one-turn directive:
    // the numeric adaptivePace has already been adjusted by ConversationManager,
    // and this tells the tutor to acknowledge the request and change how much
    // material it delivers (agent_must_read.md §28-45, §65).
    if (paceFeedback != null) {
      systemPrompt = '$systemPrompt\n\n${_buildPaceFeedbackDirective(paceFeedback)}';
    }
    // Inject the student's mastery history (weak topics + recent lessons) so
    // the tutor adapts to actual progress rather than only the current topic
    // (agent_must_read.md §32-45, §86-96). LLM-facing: invariant English OK.
    if (masteryContext != null && masteryContext.isNotEmpty) {
      systemPrompt = '$systemPrompt\n\n$masteryContext';
    }
    // Vision Next-Term §4.3: inject the active pre-built lesson plan so the
    // live tutor reads prepared artefacts (examples, exercises, analogies)
    // instead of synthesising the course from scratch — realising the
    // "preparation dominates tokens" thesis. Built by LessonPlanContextBuilder
    // (capped to avoid prompt bloat). LLM-facing: invariant English OK.
    if (lessonPlanContext != null && lessonPlanContext.isNotEmpty) {
      systemPrompt = '$systemPrompt\n\n$lessonPlanContext';
    }
    // Structured student profile (goals, preferred methods, workload limits,
    // commitments) evolved from LongTermMemory summaries. Extends the single
    // `wellbeing_fatigue_level` recall used by the mentor so the tutor also
    // adapts to the student's stated goals and limits. LLM-facing: invariant
    // English OK.
    if (studentProfileContext != null && studentProfileContext.isNotEmpty) {
      systemPrompt = '$systemPrompt\n\n$studentProfileContext';
    }
    // Tell the tutor how much of the student-requested class hour is left on
    // every live turn, so it paces explanations/practice to the budget instead
    // of teaching as if time were unbounded (agent_must_read.md §32-47
    // "respect the requested class hour"; §100 duration specified by student).
    if (remainingMinutes != null && totalMinutes != null && totalMinutes > 0) {
      systemPrompt = '$systemPrompt\n\n${timeBudgetDirective(
        remainingMinutes: remainingMinutes,
        totalMinutes: totalMinutes,
      )}';
    }
    final userPrompt = l10n.tutorInstructionPrompt(timeContext, paceContext);
    return PromptEntry(systemPrompt: systemPrompt, userPrompt: userPrompt);
  }

  String _buildLearningStyleHint(LearningPreference prefs) {
    final hints = <String>[];
    if (prefs.prefersVisualExplanations) {
      hints.add('This student learns best with visual explanations. Use more diagrams, charts, and visual descriptions.');
    }
    if (prefs.prefersStepByStep) {
      hints.add('This student prefers step-by-step explanations. Break down complex concepts into clear steps.');
    }
    if (prefs.preferredBlockType.isNotEmpty) {
      hints.add('Preferred content type: ${prefs.preferredBlockType}.');
    }
    if (prefs.spacedRepetitionEffectiveness > 0.6) {
      hints.add('Spaced repetition is effective for this student. Include review of previously covered material.');
    }
    return hints.isEmpty ? '' : 'Learning style preferences:\n${hints.join('\n')}';
  }

  /// Builds an LLM-facing confusion-adaptation directive that is injected
  /// into the tutor system prompt when the student shows repeated difficulty
  /// (two or more consecutive signals). The confusion count is derived from
  /// `max(_consecutiveIncorrect, _consecutiveConfusionSignals)`, so the
  /// directive fires for either pathway: consecutive incorrect exercise
  /// answers, or free-text confusion signals ("I don't get it",
  /// "I'm confused", …) expressed during a teaching/feedback turn
  /// (agent_must_read.md §36).
  ///
  /// Per AGENTS.md, LLM-facing prompt strings may remain in invariant English.
  String _buildConfusionDirective(int confusionCount) {
    return 'STUDENT CONFUSION DETECTED: the student has shown difficulty '
        '$confusionCount times in a row. Adapt your next response:\n'
        '- Switch explanation modality: use a real-world analogy, '
        'a visual/physical description, or a step-by-step breakdown.\n'
        '- Ask the student to share their working or thinking process.\n'
        '- If confusion persists, suggest a brief practice session on the '
        'prerequisite concept before continuing.';
  }

  /// Builds the one-turn directive that honours an explicit pacing request.
  /// LLM-facing prompt text stays in invariant English (AGENTS.md i18n rules).
  String _buildPaceFeedbackDirective(PaceFeedback feedback) {
    switch (feedback) {
      case PaceFeedback.slower:
        return 'STUDENT PACING FEEDBACK: the student just asked you to slow '
            'down. Adapt this response:\n'
            '- Acknowledge the request in one short sentence and reassure the '
            'student that you will go slower.\n'
            '- Cover only one idea at a time; shrink the amount of new content '
            'and pause before adding another step.\n'
            '- End with a quick understanding check (e.g. "Does that make '
            'sense so far?").';
      case PaceFeedback.faster:
        return 'STUDENT PACING FEEDBACK: the student just asked you to move '
            'faster. Adapt this response:\n'
            '- Acknowledge the request briefly and raise the pace of the '
            'lesson.\n'
            '- Skip redundant recap, combine obvious steps, and move to the '
            'next idea sooner.\n'
            '- Keep the material correct and still end with a quick check '
            'question.';
    }
  }

  /// Builds the per-turn time-budget directive from the student-requested
  /// class hour (agent_must_read.md §32-47, §100). LLM-facing prompt text stays
  /// in invariant English per AGENTS.md.
  ///
  /// The thresholds make the tutor's behaviour change as the lesson clock runs
  /// down instead of only after the final minute: normal pacing → prioritise
  /// the objective and planned practice → stop opening new material and wrap
  /// up → close the lesson once the budget is spent.
  ///
  /// Public because image-analysis turns bypass [tutorMessage] but are still
  /// live tutoring turns that must respect the same class hour.
  String timeBudgetDirective({
    required int remainingMinutes,
    required int totalMinutes,
  }) {
    final remaining = remainingMinutes < 0
        ? 0
        : (remainingMinutes > totalMinutes ? totalMinutes : remainingMinutes);
    if (remaining <= 0) {
      return 'CLASS TIME IS UP: the student-requested $totalMinutes-minute '
          'class has ended. Do not introduce or continue new material. Give a '
          'two-sentence recap of what was covered, state the homework or '
          'practice assigned, and ask whether the student wants to stop here.';
    }
    if (remaining <= _finalMinutesThreshold) {
      return 'TIME BUDGET: only $remaining of $totalMinutes minutes remain. '
          'Stop opening new sub-topics. Finish the current idea in two '
          'sentences, assign a short practice/homework item from the lesson '
          'plan, and move into the wrap-up now.';
    }
    final wrapUpThreshold = math.max(
      _wrapUpMinutesFloor,
      (totalMinutes * _wrapUpFraction).ceil(),
    );
    if (remaining <= wrapUpThreshold) {
      return 'TIME BUDGET: $remaining of $totalMinutes minutes remain. '
          'Prioritise the lesson objective: close the current explanation, '
          'run the planned exercise/check, and keep the recap ready before '
          'time runs out. Do not start a new topic.';
    }
    return 'TIME BUDGET: $remaining of $totalMinutes minutes remain in this '
        'class. Pace the lesson so the objective and planned practice finish '
        'inside the budget; do not overrun the requested class hour.';
  }

  PromptEntry summary({
    required String topicTitle,
    required int exerciseCount,
    required int correctCount,
    required double confidenceRating,
    required double adaptivePace,
  }) {
    final l10n = lookupAppLocalizations(Locale(localeName));
    return PromptEntry(
      systemPrompt: '${l10n.summarySystemPrompt}${_languageInstruction(l10n)}',
      userPrompt: l10n.summaryUserPrompt(
        topicTitle, 
        exerciseCount, 
        correctCount,
        (confidenceRating * 100).round(),
        adaptivePace.toStringAsFixed(1), // LLM-facing: invariant period format OK
      ),
    );
  }

  PromptEntry recap({
    required String topicTitle,
    required int exerciseCount,
    required int correctCount,
    required int confidencePercent,
    required String conversation,
  }) {
    final l10n = lookupAppLocalizations(Locale(localeName));
    return PromptEntry(
      systemPrompt: '${l10n.recapSystemPrompt}${_languageInstruction(l10n)}',
      userPrompt: l10n.recapUserPrompt(
        topicTitle,
        exerciseCount,
        correctCount,
        confidencePercent,
        conversation,
      ),
    );
  }

  PromptEntry evaluateExercise({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
  }) {
    final l10n = lookupAppLocalizations(Locale(localeName));
    final userPrompt = evaluationPromptTemplate(
      l10n: l10n,
      subjectId: subjectId,
      topicTitle: topicTitle,
      question: question,
      studentAnswer: studentAnswer,
    );
    return PromptEntry(
      systemPrompt: '${l10n.evaluationSystemPrompt}${_languageInstruction(l10n)}',
      userPrompt: userPrompt,
    );
  }
}



