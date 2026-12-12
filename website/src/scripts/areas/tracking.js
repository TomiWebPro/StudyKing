const rangeData = {
  week: { mastery: 64, syllabus: 52, retention: 81 },
  term: { mastery: 71, syllabus: 63, retention: 84 },
  all: { mastery: 78, syllabus: 74, retention: 88 },
};

export const topics = [
  { name: "Organic Chemistry", value: 72, detail: "Weakest topic · stereochemistry · 3 questions at risk" },
  { name: "Calculus II", value: 64, detail: "Weakest topic · series convergence · 5 questions at risk" },
  { name: "Spanish B2", value: 48, detail: "Weakest topic · subjunctive · 8 questions at risk" },
  { name: "US History", value: 86, detail: "Strongest topic · reconstruction era · review in 9 days" },
];

export function trackingDemo() {
  return {
    range: "week",
    topics,
    selected: null,
    heat: [],

    init() {
      const cells = [];
      for (let week = 0; week < 12; week += 1) {
        for (let day = 0; day < 7; day += 1) {
          const base = (Math.sin(week * 1.7 + day * 2.3) + 1) / 2;
          const level = Math.round(Math.min(4, Math.max(0, base * 4 + (week > 7 ? 0.8 : 0))));
          cells.push({
            level,
            title: `Week ${week + 1} · ${(level * 0.8 + 0.2).toFixed(1)}h studied`,
          });
        }
      }
      this.heat = cells;
    },

    get data() {
      return rangeData[this.range];
    },
    get mastery() {
      return this.data.mastery;
    },
    get syllabus() {
      return this.data.syllabus;
    },
    get retention() {
      return this.data.retention;
    },
    get detail() {
      return this.selected === null
        ? "Tap a subject to see what’s at risk."
        : `${this.topics[this.selected].name} · ${this.topics[this.selected].detail}`;
    },
  };
}
