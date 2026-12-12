const nudges = [
  {
    title: "You focus best 7–9pm.",
    body: "Stereochemistry review is due. 18 questions, 12 minutes. Want to start?",
    action: "Study now",
    snooze: "Snooze 20m",
  },
  {
    title: "Spanish is slipping.",
    body: "8 subjunctive questions are at risk of being forgotten. Try a 9-minute review.",
    action: "Review now",
    snooze: "Tonight",
  },
  {
    title: "21-day streak.",
    body: "One 10-minute session keeps it alive. Just 3 questions to go.",
    action: "Finish goal",
    snooze: "Skip today",
  },
];

const lateNudge = {
  title: "It's late. Close the book.",
  body: "You've done 41 minutes. Tomorrow's session is set for 7pm. Rest is part of the plan.",
  action: "Okay, stop",
  snooze: "5 more min",
};

const hintFor = (index) => `Sample reminder ${index + 1} of ${nudges.length}`;

export function nudgesDemo() {
  return {
    index: 0,
    late: false,
    shown: nudges[0],
    hint: hintFor(0),
    swapping: false,

    get time() {
      return this.late ? "23:40" : "19:00";
    },
    paint(next, hint) {
      this.swapping = true;
      clearTimeout(this.timer);
      this.timer = setTimeout(() => {
        this.shown = next;
        this.hint = hint;
        this.swapping = false;
      }, 180);
    },
    advance() {
      if (this.late) {
        this.late = false;
        this.paint(nudges[this.index], hintFor(this.index));
        return;
      }
      this.index = (this.index + 1) % nudges.length;
      this.paint(nudges[this.index], hintFor(this.index));
    },
    setLate(checked) {
      this.late = checked;
      this.paint(checked ? lateNudge : nudges[this.index], checked ? "Sample bedtime reminder" : hintFor(this.index));
    },
  };
}
