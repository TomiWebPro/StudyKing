const X0 = 40;
const X1 = 500;
const Y0 = 220;
const Y1 = 20;
const DAYS = 30;

const px = (day) => X0 + (day / DAYS) * (X1 - X0);
const py = (pct) => Y0 - (pct / 100) * (Y0 - Y1);

const decaySegment = (t0, v0, t1, v1, steps) => {
  const points = [];
  for (let i = 1; i <= steps; i += 1) {
    const u = i / steps;
    const t = t0 + (t1 - t0) * u;
    // Power-law forgetting: steep early drop, long flattening tail.
    points.push([t, v0 - (v0 - v1) * Math.pow(u, 0.45)]);
  }
  return points;
};

const buildCram = () => {
  const pts = [[0, 0], [0.15, 75], ...decaySegment(0.15, 75, DAYS, 2, 140)];
  return { pts, reviews: [[0.15, 75]] };
};

const buildKing = () => {
  const pts = [[0, 0], [0.15, 75]];
  const reviews = [[0.15, 75]];
  // [from day, from value, to day, value at drop, value after review]
  const cycles = [
    [0.15, 75, 2, 60, 85],
    [2, 85, 7, 68, 93],
    [7, 93, 16, 80, 100],
    [16, 100, DAYS, 97, null],
  ];
  cycles.forEach(([t0, v0, t1, v1, after]) => {
    pts.push(...decaySegment(t0, v0, t1, v1, 40));
    if (after != null) {
      pts.push([t1, after]); // vertical jump: the review
      reviews.push([t1, after]);
    }
  });
  return { pts, reviews };
};

const toPath = (points) =>
  "M" + points.map(([day, pct]) => `${px(day).toFixed(1)},${py(pct).toFixed(1)}`).join(" L");

const queueItems = [
  // [name, mastery, tracking subject index]
  ["Cell structure", 94, 0],
  ["Reconstruction era", 91, 3],
  ["SN1 vs SN2", 88, 0],
  ["Stereochemistry", 72, 0],
  ["Integration by parts", 65, 1],
  ["Subjunctive mood", 54, 2],
  ["Carbocation stability", 47, 0],
  ["Series convergence", 39, 1],
].sort((a, b) => b[1] - a[1]);

// Matches the app's at-risk line: risk depends on mastery, never on the filter.
const AT_RISK = 50;

export function memoryDemo() {
  return {
    mode: "king",
    drawing: false,
    threshold: 70,
    AT_RISK,
    items: queueItems,

    init() {
      this.$nextTick(() => {
        this.drawing = true;
      });
    },
    setMode(mode) {
      this.mode = mode;
      this.drawing = false;
      this.$nextTick(() => {
        requestAnimationFrame(() => {
          this.drawing = true;
        });
      });
    },
    get curve() {
      return this.mode === "cram" ? buildCram() : buildKing();
    },
    get comparison() {
      return this.mode === "cram" ? buildKing() : buildCram();
    },
    get curveD() {
      return toPath(this.curve.pts);
    },
    get comparisonD() {
      return toPath(this.comparison.pts);
    },
    get dotsMarkup() {
      // Fixed, internal data only. innerHTML keeps the circles in the SVG namespace.
      return this.curve.reviews
        .map(([day, value]) => `<circle cx="${px(day).toFixed(1)}" cy="${py(value).toFixed(1)}" r="4.5"><title>review</title></circle>`)
        .join("");
    },
    get day30() {
      return Math.round(this.curve.pts.at(-1)[1]) + "%";
    },
    get reviewDays() {
      return this.mode === "cram" ? "One session. No follow-up." : "Reviews on days 2, 7 and 16.";
    },

    get skipped() {
      return this.items.filter(([, mastery]) => mastery >= this.threshold).length;
    },
    get reviewed() {
      return this.items.length - this.skipped;
    },
    get risky() {
      return this.items.filter(([, mastery]) => mastery < this.AT_RISK).length;
    },
    get queue() {
      return this.items.map(([name, mastery, subject]) => {
        const known = mastery >= this.threshold;
        const risk = mastery < this.AT_RISK;
        return {
          name,
          mastery,
          subject,
          cls: known ? "skipped" : risk ? "risk" : "review",
          label: `${mastery}% · ${known ? "known" : risk ? "at risk" : "review"}`,
        };
      });
    },
    go(subject) {
      this.$dispatch("go-topic", subject);
      document
        .querySelector("#tracking")
        ?.scrollIntoView({ behavior: "smooth", block: "start" });
    },
    get note() {
      return `${this.risky} ${this.risky === 1 ? "topic is" : "topics are"} under ${AT_RISK}% mastery and ${this.risky === 1 ? "stays" : "stay"} at risk. Raising the bar adds review, not risk.`;
    },
  };
}
