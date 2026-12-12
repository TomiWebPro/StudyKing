const examples = {
  "Organic chemistry": ["Read a carbon skeleton", "Name functional groups", "Draw stereoisomers", "Predict reaction products", "Review missed reactions"],
  Guitar: ["Tune by ear", "Play your first chord", "Switch chords smoothly", "Strum in rhythm", "Play a complete song"],
  Photograph: ["Find a dark sky", "Focus on the stars", "Choose an exposure", "Capture star trails", "Edit a night photo"],
  "Calculus II": ["Integration by parts", "Partial fractions", "Improper integrals", "Series convergence", "Taylor series practice"],
  "Spanish B2": ["Tell a story in the past", "Give advice", "Practice the subjunctive", "Defend an opinion", "Mock conversation"],
  Python: ["Run a script", "Store data in variables", "Write a loop", "Define a function", "Build a quiz game"],
};

const fallback = ["Check your starting level", "Learn the essentials", "Work through examples", "Try it on your own", "Review weak spots"];
const lessonCounts = [3, 5, 6, 4, 2];

// Sample only. Nothing typed here leaves the page.
export function buildPlan(rawGoal) {
  const goal = rawGoal.trim() || "Teach me guitar in 30 days";
  const key = Object.keys(examples).find((name) => goal.toLowerCase().includes(name.split(" ")[0].toLowerCase()));
  const modules = examples[key] || fallback;
  const duration = goal.match(/\b(\d{1,3})\s*days?\b/i);
  const days = duration ? Number(duration[1]) : 0;

  const rows = modules.map((name, index) => {
    if (days >= modules.length) {
      const first = Math.floor((days * index) / modules.length) + 1;
      const last = Math.floor((days * (index + 1)) / modules.length);
      return { name, count: first === last ? `Day ${first}` : `Days ${first}–${last}` };
    }
    return { name, count: `${lessonCounts[index]} lessons` };
  });

  return {
    title: goal,
    rows,
    caption: days >= modules.length
      ? `Sample plan · ${days} days · Quizzes and spaced reviews`
      : "Sample plan · 20 lessons · 160 questions · Spaced reviews",
  };
}

export function plannerDemo() {
  return {
    source: "generate",
    goal: "",
    plan: null,
    setSource(next) {
      this.source = next;
      this.plan = null;
      if (next === "generate") this.$nextTick(() => this.$refs.topic?.focus());
    },
    pickTopic(topic) {
      this.goal = topic;
      this.build();
    },
    build() {
      this.plan = buildPlan(this.source === "upload" ? "Organic chemistry" : this.goal);
    },
  };
}
