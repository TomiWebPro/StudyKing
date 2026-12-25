import Alpine from "alpinejs";

import { choice } from "./widgets/choice.js";
import { siteNav } from "./areas/nav.js";
import { plannerDemo } from "./areas/planner.js";
import { costDemo } from "./areas/cost.js";
import { tutorMarket } from "./areas/tutor-market.js";
import { lessonDemo } from "./areas/lesson.js";
import { trackingDemo } from "./areas/tracking.js";
import { nudgesDemo } from "./areas/nudges.js";
import { memoryDemo } from "./areas/memory.js";
import { providerDemo } from "./areas/providers.js";
import { tourDialog } from "./areas/tour.js";

Alpine.data("choice", choice);
Alpine.data("siteNav", siteNav);
Alpine.data("plannerDemo", plannerDemo);
Alpine.data("costDemo", costDemo);
Alpine.data("tutorMarket", tutorMarket);
Alpine.data("lessonDemo", lessonDemo);
Alpine.data("trackingDemo", trackingDemo);
Alpine.data("nudgesDemo", nudgesDemo);
Alpine.data("memoryDemo", memoryDemo);
Alpine.data("providerDemo", providerDemo);
Alpine.data("tourDialog", tourDialog);

window.Alpine = Alpine;

const start = () => Alpine.start();
if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", start, { once: true });
} else {
  start();
}
