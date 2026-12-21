// Illustrative weekly market. At price P, demand is 200 - 5P hours
// and human supply is 5P. AI adds a fixed number of hours at each price.
const usd = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD", maximumFractionDigits: 0 });

export function tutorMarket() {
  return {
    added: 40,
    get price() { return (200 - this.added) / 10; },
    get human() { return 5 * this.price; },
    get total() { return this.human + this.added; },
    get earnings() { return usd.format(this.price * this.human); },
    get change() { return (this.price * this.human / 2000 - 1).toLocaleString("en-US", { style: "percent" }); },

    init() {
      if (matchMedia("(prefers-reduced-motion: reduce)").matches || !window.IntersectionObserver) return;
      const chart = this.$el.querySelector(".market-plot");
      chart.classList.add("before-shift");
      const observer = new IntersectionObserver(([entry]) => {
        if (!entry.isIntersecting) return;
        chart.classList.remove("before-shift");
        observer.disconnect();
      }, { threshold: 0.4 });
      observer.observe(chart);
    },
  };
}
