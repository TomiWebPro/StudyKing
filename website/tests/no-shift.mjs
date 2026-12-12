// Layout-invariant regression test: no widget interaction may move later page
// content. After EVERY single interaction step the test asserts:
//   1. every top-level section top is pixel-identical to baseline, and
//   2. the document height is identical to baseline, and
//   3. nothing overflows horizontally.
// The only exception is the lesson card: its top stays anchored while its
// bottom (and therefore later sections) may grow downward as you answer.
// Nav order must match page order, otherwise this file fails.
//
// Run: npm run test:layout (serves dist on :4333, then checks).
import { spawn } from "node:child_process";
import { chromium } from "playwright-core";

const PORT = 4333;
const BASE_URL = `http://127.0.0.1:${PORT}/`;
const WIDTHS = [1440, 1024, 768, 390, 320];
const LONG_GOAL =
  "Teach me advanced organic chemistry from scratch in 30 days with daily practice exams and quizzes";

const failures = [];
const check = (name, cond, extra = "") => {
  if (cond) console.log(`  ok   ${name}`);
  else {
    console.log(`  FAIL ${name} ${extra}`);
    failures.push(name);
  }
};

async function snapshot(page) {
  return page.evaluate(() => {
    const top = (el) => Math.round(el.getBoundingClientRect().top + window.scrollY);
    return {
      docH: document.body.scrollHeight,
      xOverflow:
        document.documentElement.scrollWidth -
        document.documentElement.clientWidth,
      tops: [...document.querySelectorAll("main > *, footer")].map((el) => ({
        tag: el.tagName.toLowerCase(),
        id: el.id || null,
        top: top(el),
      })),
      cardTop: document.querySelector(".exercise")
        ? top(document.querySelector(".exercise"))
        : null,
    };
  });
}

function topsEqual(a, b) {
  if (a.length !== b.length) return false;
  return a.every((s, i) => s.top === b[i].top);
}

// Strict: nothing anywhere on the page may have moved.
async function expectStable(page, base, name) {
  const now = await snapshot(page);
  check(`${name}: sections unmoved`, topsEqual(base.tops, now.tops));
  check(
    `${name}: document height stable`,
    base.docH === now.docH,
    `(${base.docH} -> ${now.docH})`,
  );
  check(`${name}: no horizontal overflow`, now.xOverflow <= 0);
}

// Lesson contract: card top anchored, everything above the lesson unmoved,
// bottom may push down.
async function expectLesson(page, base, name) {
  const now = await snapshot(page);
  const lessonIdx = base.tops.findIndex((s) => s.id === "lesson");
  check(
    `${name}: card top anchored`,
    base.cardTop === now.cardTop,
    `(${base.cardTop} -> ${now.cardTop})`,
  );
  check(
    `${name}: sections above lesson unmoved`,
    topsEqual(base.tops.slice(0, lessonIdx + 1), now.tops.slice(0, lessonIdx + 1)),
  );
  check(`${name}: no horizontal overflow`, now.xOverflow <= 0);
}

async function setData(page, rootSel, patch) {
  await page.evaluate(
    ([sel, p]) => {
      const root = document.querySelector(sel);
      Object.assign(window.Alpine.$data(root), p);
      return window.Alpine.nextTick();
    },
    [rootSel, patch],
  );
}

async function checkNavOrder(page) {
  const result = await page.evaluate(() => {
    const links = [...document.querySelectorAll("#primary a")].map((a) =>
      a.getAttribute("href"),
    );
    const order = [...document.querySelectorAll("main [id]")].map(
      (el) => `#${el.id}`,
    );
    const missing = links.filter((h) => !order.includes(h));
    const idx = links.map((h) => order.indexOf(h));
    const inOrder =
      missing.length === 0 && idx.every((v, i) => i === 0 || idx[i - 1] < v);
    return { links, missing, inOrder };
  });
  check(
    "nav order matches page order",
    result.inOrder,
    `(${result.links.join(" ")})`,
  );
}

async function runWidth(browser, width) {
  console.log(`width ${width}`);
  const page = await browser.newPage({ viewport: { width, height: 900 } });
  await page.goto(BASE_URL, { waitUntil: "load" });
  await page.evaluate(() => document.fonts.ready);
  const tick = () => page.evaluate(() => window.Alpine.nextTick());
  const base = await snapshot(page);
  check("baseline: no horizontal overflow", base.xOverflow <= 0);
  if (width === WIDTHS[0]) await checkNavOrder(page);

  // 1. Every disclosure opens as an overlay: check open AND close states.
  const summaries = await page.$$("details > summary");
  for (const [i, summary] of summaries.entries()) {
    await summary.click();
    await tick();
    await expectStable(page, base, `disclosure ${i} open`);
    await summary.click();
    await tick();
    await expectStable(page, base, `disclosure ${i} closed`);
  }

  // 2. Tour dialog opens/closes without touching the document.
  await page.click(".tour-open");
  await page.waitForTimeout(400);
  check(
    "tour dialog opens",
    (await page.evaluate(() => document.querySelector("#tourDialog").open)) ===
      true,
  );
  await expectStable(page, base, "tour dialog open");
  await page.click(".tour-dialog form button");
  await tick();
  await expectStable(page, base, "tour dialog closed");

  // 3. Mobile menu opens/closes without touching the document.
  if (width <= 950) {
    await page.click(".menu");
    await tick();
    await expectStable(page, base, "mobile menu open");
    await page.keyboard.press("Escape");
    await tick();
    await expectStable(page, base, "mobile menu closed");
  }

  // 4. Every cost slider at min then max: totals change, layout does not.
  for (const [field, min, max] of [
    ["hours", 1, 10],
    ["ratePos", 0, 1000],
    ["weeks", 1, 52],
    ["inPos", 0, 1000],
    ["cachedPct", 50, 97],
    ["outPos", 0, 1000],
    ["inPricePos", 0, 1000],
    ["outPricePos", 0, 1000],
  ]) {
    await setData(page, "#cost", { [field]: min });
    await expectStable(page, base, `cost ${field}=${min}`);
    await setData(page, "#cost", { [field]: max });
    await expectStable(page, base, `cost ${field}=${max}`);
  }

  // 5. Memory thresholds + modes: queue relabels, layout does not.
  for (const t of [50, 60, 65, 80, 95]) {
    await setData(page, "#memory", { threshold: t });
    await expectStable(page, base, `memory threshold ${t}`);
  }
  for (const [i, label] of ["Learn", "Cram"].entries()) {
    await page.click(`.retention-head .tabs button:nth-child(${i + 1})`);
    await tick();
    await expectStable(page, base, `memory mode ${label}`);
    void label;
  }

  // 6. Tracking ranges + every topic: rings refill, layout does not.
  for (const label of ["Week", "Term", "All time"]) {
    await page.click(`.tracker-head .tabs button:has-text("${label}")`);
    await tick();
    await expectStable(page, base, `tracking range ${label}`);
  }
  for (const [i, topic] of (await page.$$(".topic")).entries()) {
    await topic.click();
    await tick();
    await expectStable(page, base, `tracking topic ${i}`);
  }

  // 7. Nudges cycle + late mode.
  for (let i = 0; i < 3; i++) {
    await page.click(".nudge-actions button");
    await page.waitForTimeout(300);
    await expectStable(page, base, `nudge cycle ${i}`);
  }
  await page.click("#lateToggle");
  await page.waitForTimeout(300);
  await expectStable(page, base, "nudges late on");
  await page.click(".nudge-actions button");
  await page.waitForTimeout(300);
  await expectStable(page, base, "nudges late cycle");
  await page.click("#lateToggle");
  await page.waitForTimeout(300);
  await expectStable(page, base, "nudges late off");

  // 8. Lasting tabs + provider chips.
  for (const label of ["Blank chat", "StudyKing"]) {
    await page.click(`.lasting-tabs button:has-text("${label}")`);
    await tick();
    await expectStable(page, base, `lasting tab ${label}`);
  }
  for (const [i, chip] of (await page.$$(".providers .chips button")).entries()) {
    await chip.click();
    await tick();
    await expectStable(page, base, `provider chip ${i}`);
  }

  // 9. Planner: source tabs, topic chips, generation on both tabs.
  await page.click(`.builder .tabs button:has-text("Use my materials")`);
  await tick();
  await expectStable(page, base, "planner materials tab");
  await page.click("#syllabusRun");
  await tick();
  await expectStable(page, base, "planner materials result");
  await page.click(`.builder .tabs button:has-text("Start with an idea")`);
  await tick();
  await expectStable(page, base, "planner generate tab");
  await page.fill("#syllabusTopic", LONG_GOAL);
  await tick();
  await expectStable(page, base, "planner long goal typed");
  await page.click("#syllabusRun");
  await tick();
  await expectStable(page, base, "planner long goal result");
  await page.fill("#syllabusTopic", "Guitar");
  await page.click("#syllabusRun");
  await tick();
  await expectStable(page, base, "planner short goal result");
  await page.click(".plan-empty .chips button:first-child").catch(() => {});
  await page.click(".builder-form .chips button:first-child");
  await tick();
  await expectStable(page, base, "planner topic chip");

  // 10. Lesson: every subject through hint, AI, answer, support, review.
  // Card top anchored; bottom may push down.
  const subjects = await page.$$(".subjects button");
  for (let s = 0; s < subjects.length; s++) {
    await subjects[s].click();
    await tick();
    await expectLesson(page, base, `lesson s${s} start`);
    for (const [b, label] of ["hint", "ai"].entries()) {
      await page.click(`.assist-row button:nth-child(${b + 1})`);
      await tick();
      await expectLesson(page, base, `lesson s${s} ${label} open`);
      await page.click(`.assist-row button:nth-child(${b + 1})`);
      await tick();
      await expectLesson(page, base, `lesson s${s} ${label} closed`);
    }
    for (const step of ["start", "support", "review"]) {
      await page.locator(".answers button").first().click();
      await tick();
      await expectLesson(page, base, `lesson s${s} ${step} answered`);
      await page.click(".next");
      await tick();
      await expectLesson(page, base, `lesson s${s} ${step} next`);
    }
  }

  await page.close();
}

async function main() {
  const server = spawn(
    "npx",
    ["astro", "preview", "--port", String(PORT), "--host", "127.0.0.1"],
    { cwd: new URL("..", import.meta.url).pathname, stdio: "pipe" },
  );
  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error("preview timeout")), 30000);
    server.stdout.on("data", (d) => {
      if (/Local|Network|ready/i.test(String(d))) {
        clearTimeout(timer);
        resolve();
      }
    });
    server.stderr.on("data", () => {});
    server.on("error", reject);
  });
  await new Promise((r) => setTimeout(r, 1500));

  const browser = await chromium.launch({
    executablePath: "/usr/bin/google-chrome",
    args: ["--no-sandbox", "--disable-dev-shm-usage"],
  });
  try {
    for (const w of WIDTHS) await runWidth(browser, w);
  } finally {
    await browser.close();
    server.kill("SIGTERM");
  }

  console.log(
    failures.length === 0
      ? `\nPASS: layout invariant holds (${WIDTHS.join("/")})`
      : `\nFAIL: ${failures.length} failing checks:\n- ${failures.join("\n- ")}`,
  );
  process.exit(failures.length === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
