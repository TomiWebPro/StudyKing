import { lessons } from "../data/lessons.js";

const DEFAULT_REVIEW = { gap: 1, streak: 0, ease: 2.5 };

// SM-2 example based on SpacedRepetitionEngine.scheduleReview. A correct
// answer has grade 4, a miss grade 1. Each point starts after feedback.
export function scheduleAnswer(correct, previous = DEFAULT_REVIEW) {
  const grade = correct ? 4 : 1;
  const streak = correct ? previous.streak + 1 : 0;
  let gap = 1;
  if (streak === 2) gap = 6;
  if (streak > 2) gap = Math.min(200, previous.gap * previous.ease);
  const difficulty = 5 - grade;
  const ease = Math.max(1.3, Math.min(5, previous.ease + (0.1 - difficulty * (0.08 + difficulty * 0.02))));
  return { gap, streak, ease };
}

export function lessonDemo() {
  return {
    subjects: lessons,
    activeSubject: 0,
    step: "start",
    answered: false,
    selected: null,
    hintOpen: false,
    aiOpen: false,
    nextStep: "start",
    nextLabel: "Next question",
    firstReview: null,
    feedbackText: "",
    feedbackDue: "",
    feedbackReason: "",

    get subject() {
      return this.subjects[this.activeSubject];
    },
    get isReview() {
      return this.step === "review";
    },
    get spanish() {
      return this.activeSubject === 2;
    },
    get question() {
      const source = this.isReview ? this.subject.start : this.subject[this.step];
      if (!this.isReview) return source;
      // Move the options so recall, not button position, answers the question.
      return {
        ...source,
        options: [...source.options.slice(1), source.options[0]],
        answer: (source.answer + source.options.length - 1) % source.options.length,
      };
    },
    get title() {
      return this.isReview ? "Tomorrow’s review" : this.subject.title;
    },
    get teaching() {
      return this.isReview ? "Imagine a day has passed. Can you do it from memory?" : this.question.tip;
    },
    get counter() {
      if (this.isReview) return "Day 1 · Simulation";
      return this.step === "start" ? "Question 1 of 2" : "Question 2 of 2";
    },

    chooseSubject(subjectIndex) {
      this.activeSubject = subjectIndex;
      this.reset("start");
    },
    reset(step) {
      this.step = step;
      this.answered = false;
      this.selected = null;
      this.hintOpen = false;
      this.aiOpen = false;
      this.feedbackText = "";
      this.feedbackDue = "";
      this.feedbackReason = "";
      this.nextLabel = "Next question";
      this.$nextTick(() => this.$refs.topic?.focus({ preventScroll: true }));
    },
    answer(index) {
      if (this.answered) return;
      const question = this.question;
      const correct = index === question.answer;
      this.selected = index;
      this.answered = true;

      const result = correct ? "That’s right! " : `The answer is ${question.options[question.answer].replace(/\.$/, "")}. `;
      this.feedbackText = result + question.why;

      if (this.step === "start") {
        this.firstReview = scheduleAnswer(correct);
        this.nextStep = correct ? "stretch" : "support";
        this.nextLabel = correct ? "Try a challenge" : "Take a smaller step";
      } else if (this.step === "review") {
        const { gap } = scheduleAnswer(correct, this.firstReview);
        const reason = !correct
          ? "A miss resets the gap."
          : this.firstReview.streak
            ? "Two correct answers in a row stretch the gap."
            : "Your first correct answer starts a new streak.";
        this.feedbackDue = gap === 1 ? "Review again in 1 day." : `Review again in ${gap} days.`;
        this.feedbackReason = reason;
        this.nextStep = "start";
        this.nextLabel = "Restart lesson";
      } else {
        this.feedbackText += " Tomorrow, try the first question again without the hint.";
        this.nextStep = "review";
        this.nextLabel = "Jump to tomorrow";
      }

      this.$nextTick(() => this.$refs.next?.focus({ preventScroll: true }));
    },
    nextQuestion() {
      if (!this.answered) return;
      this.reset(this.nextStep);
    },
  };
}
