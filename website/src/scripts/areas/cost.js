const cash = new Intl.NumberFormat("en-US", {
  style: "currency",
  currency: "USD",
  minimumFractionDigits: 2,
  maximumFractionDigits: 2,
});
const cash0 = new Intl.NumberFormat("en-US", {
  style: "currency",
  currency: "USD",
  minimumFractionDigits: 0,
  maximumFractionDigits: 0,
});
const decimal = new Intl.NumberFormat("en-US");
const compact = new Intl.NumberFormat("en-US", { notation: "compact" });

// Cached input is rebilled at a fraction of the list price (Anthropic-style
// prompt caching is ~10%). Stated in the UI so the demo never hides it.
const CACHED_RATE = 0.1;

const money = (value) => (value > 0 && value < 0.01 ? "<$0.01" : cash.format(value));

// Non-linear slider mapping: the thumb travels 0–1000 linearly, the value
// follows a power curve, so every default lands on the 60% mark while the
// original maximums stay untouched.
const curve = (pos, min, max, gamma, step) => {
  const raw = min + (max - min) * Math.pow(pos / 1000, gamma);
  return Math.round(raw / step) * step;
};

// Two straight segments with the joint at the 60% thumb mark, so the left
// part of the slider reads linearly from the minimum up to the default.
const piecewise = (pos, min, mid, max) => {
  const raw =
    pos <= 600 ? min + ((mid - min) * pos) / 600 : mid + ((max - mid) * (pos - 600)) / 400;
  return Math.round(raw / 0.05) * 0.05;
};

export function costDemo() {
  return {
    hours: 3,
    ratePos: 600, // 0–1000 thumb on a power curve: $30 lands at 60%, max stays $200
    weeks: 36,
    inPos: 600,
    cachedPct: 80,
    outPos: 600,
    inPricePos: 600,
    outPricePos: 600,

    get totalHours() {
      return this.hours * this.weeks;
    },
    get perHour() {
      const fresh = this.inTokens * (1 - this.cachedPct / 100) * this.inPrice;
      const cached = this.inTokens * (this.cachedPct / 100) * this.inPrice * CACHED_RATE;
      return (fresh + cached + this.outTokens * this.outPrice) / 1e6;
    },
    get rate() {
      // Piecewise: linear $2–$30 over the left 60% of travel, then $30–$200.
      if (this.ratePos <= 600) return Math.round(2 + ((30 - 2) * this.ratePos) / 600);
      return Math.round(30 + ((200 - 30) * (this.ratePos - 600)) / 400);
    },
    get tutorCost() {
      return money(this.totalHours * this.rate);
    },
    get aiCost() {
      return money(this.totalHours * this.perHour);
    },
    get hoursLabel() {
      return decimal.format(this.hours);
    },
    get rateLabel() {
      return cash0.format(this.rate);
    },
    get weeksLabel() {
      return decimal.format(this.weeks);
    },
    get inTokens() {
      return curve(this.inPos, 500000, 10000000, 1.9556, 100000);
    },
    get outTokens() {
      return curve(this.outPos, 500000, 10000000, 5.7677, 50000);
    },
    get inPrice() {
      // Piecewise linear like the rate slider: $0–$1 across the left 60%.
      return piecewise(this.inPricePos, 0, 1, 30);
    },
    get outPrice() {
      // Two joints: $4 at 60%, $15 at 85%, $150 at the top — fine control
      // where hosted prices actually live, full range preserved.
      const pos = this.outPricePos;
      if (pos <= 600) return Math.round(((4 * pos) / 600 / 0.05)) * 0.05;
      if (pos <= 850) return Math.round(((4 + ((11 * (pos - 600)) / 250)) / 0.05)) * 0.05;
      return Math.round(((15 + ((135 * (pos - 850)) / 150)) / 0.05)) * 0.05;
    },
    get inTokensLabel() {
      return compact.format(this.inTokens);
    },
    get cachedLabel() {
      return `${this.cachedPct}%`;
    },
    get outTokensLabel() {
      return compact.format(this.outTokens);
    },
    get inPriceLabel() {
      return cash.format(this.inPrice);
    },
    get outPriceLabel() {
      return cash.format(this.outPrice);
    },
    get formula() {
      const perHour = this.perHour.toLocaleString("en-US", {
        style: "currency",
        currency: "USD",
        minimumFractionDigits: 2,
        maximumFractionDigits: 5,
      });
      const hours = `${decimal.format(this.totalHours)} ${this.totalHours === 1 ? "hour" : "hours"}`;
      return `${hours} · ${perHour}/hour · ${this.cachedPct}% cached`;
    },
  };
}
