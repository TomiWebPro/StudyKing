// Enums file with proper TypeAdapters

enum QuestionType {
  singleChoice,
  multiChoice,
  typedAnswer,
  canvas,
  essay,
  stepByStep,
  mathExpression,
  graphDrawing,
  fileUpload,
  audioRecording,
}

enum SourceType {
  pdf,
  syllabus,
  textbook,
  video,
  lectureNotes,
  externalResource,
  image,
  webPage,
  audio,
  document,
}

enum ProcessingStatus {
  pending,
  extracting,
  classifying,
  summarizing,
  generatingQuestions,
  generatingFlashcards,
  validating,
  completed,
  failed,
}

enum LessonBlockType {
  text,
  example,
  exercise,
  slide,
  quiz,
  summary,
  visual,
  analogy,
}

enum SlideType {
  title,
  concept,
  definition,
  formula,
  example,
  summary,
  quiz,
  reference,
  tableOfContents,
}

enum GeneratedBy {
  ai,
  manual,
  hybrid,
}

/// Validation status for AI-generated artefacts (vision_next_term.md §4.3:
/// "every auto-created artefact is marked `ai-generated + validation status`
/// until human/validator approves").
///
/// - `pending`: artefact was auto-created and has not yet been reviewed/approved.
/// - `approved`: artefact has been validated and is trustworthy.
/// - `needsReview`: automated validation flagged problems; a human must
///   review/fix before the artefact is trusted (#2746). Appended after
///   `approved` so stored indices 0/1 keep their meaning.
enum ValidationStatus {
  pending,
  approved,
  needsReview,
}

/// Whether a question's answer key has been independently verified (#3309).
///
/// [ValidationStatus] only says the question is structurally well-formed; it
/// says nothing about whether the stored correct answer is actually right.
/// Key verification is tracked separately so a structurally valid question
/// with an unchecked key can never masquerade as a vetted one.
///
/// - `unverified`: no independent check of the key has happened (default,
///   and the state of every legacy row).
/// - `verified`: the key was confirmed by [VerificationSource].
/// - `inconclusive`: a check ran but could not decide; still needs review.
enum AnswerVerification {
  unverified,
  verified,
  inconclusive,
}

/// Who produced [AnswerVerification] for a question's answer key.
enum VerificationSource {
  none,
  humanReview,
  automatedCheck,
}
