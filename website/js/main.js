/* =========================================================
   StudyKing marketing site - interactions
   No dependencies. Everything runs locally in the page.
   ========================================================= */
(() => {
  "use strict";

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));
  const clamp = (n, min, max) => Math.min(max, Math.max(min, n));
  const usd = (n) => n.toLocaleString("en-US", { style: "currency", currency: "USD", maximumFractionDigits: 0 });

  /* ------------------------------------------------------
     Header, mobile menu, scroll progress
     ------------------------------------------------------ */
  const header = $("#siteHeader");
  const nav = $("#nav");
  const burger = $("[data-burger]");
  const progress = $("#scrollProgress");

  const onScroll = () => {
    const y = window.scrollY;
    header.classList.toggle("is-scrolled", y > 10);
    const max = document.documentElement.scrollHeight - window.innerHeight;
    progress.style.width = `${max > 0 ? (y / max) * 100 : 0}%`;
  };
  window.addEventListener("scroll", onScroll, { passive: true });
  onScroll();

  const closeMenu = () => {
    nav.classList.remove("is-open");
    burger.setAttribute("aria-expanded", "false");
    burger.setAttribute("aria-label", "Open menu");
  };
  burger.addEventListener("click", () => {
    const open = nav.classList.toggle("is-open");
    burger.setAttribute("aria-expanded", String(open));
    burger.setAttribute("aria-label", open ? "Close menu" : "Open menu");
  });
  $$("a", nav).forEach((a) => a.addEventListener("click", closeMenu));
  document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeMenu(); });

  /* ------------------------------------------------------
     Reveal on scroll
     ------------------------------------------------------ */
  const revealEls = $$(".reveal");
  if ("IntersectionObserver" in window) {
    const io = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add("in");
          io.unobserve(entry.target);
        }
      });
    }, { threshold: 0.12, rootMargin: "0px 0px -40px 0px" });
    revealEls.forEach((el) => io.observe(el));
  } else {
    revealEls.forEach((el) => el.classList.add("in"));
  }

  /* ------------------------------------------------------
     Animated stat counters
     ------------------------------------------------------ */
  const counters = $$(".stat-num");
  const runCounter = (el) => {
    const target = parseFloat(el.dataset.count || "0");
    const decimals = parseInt(el.dataset.decimals || "0", 10);
    const prefix = el.dataset.prefix || "";
    const dur = 1300;
    const start = performance.now();
    const tick = (now) => {
      const p = clamp((now - start) / dur, 0, 1);
      const eased = 1 - Math.pow(1 - p, 3);
      const val = target * eased;
      el.textContent = prefix + val.toLocaleString("en-US", {
        minimumFractionDigits: decimals,
        maximumFractionDigits: decimals,
      });
      if (p < 1) requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
  };
  if ("IntersectionObserver" in window) {
    const cio = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) { runCounter(entry.target); cio.unobserve(entry.target); }
      });
    }, { threshold: 0.5 });
    counters.forEach((el) => cio.observe(el));
  } else {
    counters.forEach((el) => {
      el.textContent = (el.dataset.prefix || "") + el.dataset.count;
    });
  }

  /* ------------------------------------------------------
     01 - Cost calculator
     ------------------------------------------------------ */
  const calcEls = {
    hours: $("#rangeHours"), rate: $("#rangeRate"), weeks: $("#rangeWeeks"), ai: $("#rangeAi"),
    outHours: $("#outHours"), outRate: $("#outRate"), outWeeks: $("#outWeeks"), outAi: $("#outAi"),
    tutor: $("#calcTutor"), aiYear: $("#calcAiYear"), save: $("#calcSave"), pct: $("#calcPct"),
    barTutor: $("#barTutor"), barAi: $("#barAi"),
  };
  const updateCalc = () => {
    const hours = parseFloat(calcEls.hours.value);
    const rate = parseFloat(calcEls.rate.value);
    const weeks = parseFloat(calcEls.weeks.value);
    const ai = parseFloat(calcEls.ai.value);

    const tutorAnnual = hours * rate * weeks;
    const aiAnnual = ai * 12;
    const saved = Math.max(0, tutorAnnual - aiAnnual);
    const pct = tutorAnnual > 0 ? Math.round((saved / tutorAnnual) * 100) : 0;

    calcEls.outHours.textContent = `${hours}`;
    calcEls.outRate.textContent = usd(rate);
    calcEls.outWeeks.textContent = `${weeks}`;
    calcEls.outAi.textContent = usd(ai);

    calcEls.tutor.textContent = usd(tutorAnnual);
    calcEls.aiYear.textContent = usd(aiAnnual);
    calcEls.save.textContent = usd(saved);
    calcEls.pct.textContent = `${pct}%`;

    calcEls.barTutor.style.width = "100%";
    calcEls.barAi.style.width = `${tutorAnnual > 0 ? clamp((aiAnnual / tutorAnnual) * 100, 1.5, 100) : 0}%`;
  };
  [calcEls.hours, calcEls.rate, calcEls.weeks, calcEls.ai].forEach((input) => {
    input.addEventListener("input", updateCalc);
  });
  updateCalc();

  /* ------------------------------------------------------
     02 - Syllabus builder
     ------------------------------------------------------ */
  const tabButtons = $$("[data-syllabus-tab]");
  const panels = $$("[data-syllabus-panel]");
  let syllabusTab = "upload";
  tabButtons.forEach((btn) => {
    btn.addEventListener("click", () => {
      syllabusTab = btn.dataset.syllabusTab;
      tabButtons.forEach((b) => {
        const active = b === btn;
        b.classList.toggle("is-active", active);
        b.setAttribute("aria-selected", String(active));
      });
      panels.forEach((p) => { p.hidden = p.dataset.syllabusPanel !== syllabusTab; });
    });
  });

  const topicInput = $("#syllabusTopic");
  $$("[data-topic]").forEach((chip) => chip.addEventListener("click", () => {
    topicInput.value = chip.dataset.topic;
    topicInput.focus();
  }));

  const planOutput = $("#syllabusPlan");
  const buildBtn = $("#syllabusRun");
  const generateBtn = $("#syllabusBuild");
  const stageNames = [
    "Foundations & diagnostic",
    "Core concepts",
    "Applied practice",
    "Exam-style synthesis",
    "Mastery review",
  ];
  let buildTimer = null;

  const renderPlan = (topic) => {
    const seed = topic.split("").reduce((sum, ch) => sum + ch.charCodeAt(0), 0);
    const modules = stageNames.map((name, i) => {
      const lessons = 3 + ((seed + i * 7) % 5);
      return { name, lessons };
    });
    const totalLessons = modules.reduce((sum, m) => sum + m.lessons, 0);
    const totalQuestions = totalLessons * 8;

    planOutput.innerHTML = `
      <div class="plan-built">
        <div class="plan-built-head">
          <div>
            <p class="card-kicker">Learning path</p>
            <h3>${topic}</h3>
          </div>
          <span class="pill pill-gold">Generated</span>
        </div>
        <div class="plan-modules">
          ${modules.map((m, i) => `
            <div class="plan-module" style="--i:${i}">
              <span class="module-index">${String(i + 1).padStart(2, "0")}</span>
              <b>${m.name}</b>
              <small>${m.lessons} lessons</small>
            </div>`).join("")}
        </div>
        <p class="plan-fine">${modules.length} modules · ${totalLessons} lessons · ${totalQuestions} questions · reviews scheduled automatically</p>
      </div>`;
  };

  const triggerBuild = () => {
    const typed = topicInput.value.trim();
    const topic = typed || "IB Chemistry HL";

    clearTimeout(buildTimer);
    planOutput.innerHTML = `
      <div class="plan-empty">
        <span class="plan-empty-icon"><svg aria-hidden="true"><use href="#i-spark"/></svg></span>
        <p>Reading your material, mapping topics, scheduling reviews…</p>
      </div>`;
    buildTimer = setTimeout(() => renderPlan(topic), 650);
  };

  buildBtn.addEventListener("click", triggerBuild);
  if (generateBtn) generateBtn.addEventListener("click", triggerBuild);
  if (topicInput) {
    topicInput.addEventListener("keydown", (e) => {
      if (e.key === "Enter") { e.preventDefault(); triggerBuild(); }
    });
  }

  /* ------------------------------------------------------
     03 - Tracking
     ------------------------------------------------------ */
  const rangeData = {
    week: { mastery: 64, syllabus: 52, retention: 81 },
    term: { mastery: 71, syllabus: 63, retention: 84 },
    all: { mastery: 78, syllabus: 74, retention: 88 },
  };
  const setRing = (ringId, valId, value) => {
    const ring = $(`#${ringId}`);
    if (ring) ring.style.setProperty("--p", value);
    const val = $(`#${valId}`);
    if (val) val.textContent = `${value}%`;
  };
  $$("[data-range]").forEach((btn) => {
    btn.addEventListener("click", () => {
      $$("[data-range]").forEach((b) => {
        const active = b === btn;
        b.classList.toggle("is-active", active);
        b.setAttribute("aria-selected", String(active));
      });
      const d = rangeData[btn.dataset.range] || rangeData.week;
      setRing("ringMastery", "valMastery", d.mastery);
      setRing("ringSyllabus", "valSyllabus", d.syllabus);
      setRing("ringRetention", "valRetention", d.retention);
    });
  });

  const topicDetail = $("#topicDetail");
  $$(".topic").forEach((topic) => {
    topic.addEventListener("click", () => {
      $$(".topic").forEach((t) => t.classList.toggle("is-active", t === topic));
      topicDetail.textContent = `${topic.dataset.topic}: ${topic.dataset.detail}`;
    });
  });

  const heatmap = $("#heatmap");
  if (heatmap) {
    const frag = document.createDocumentFragment();
    for (let w = 0; w < 12; w += 1) {
      for (let d = 0; d < 7; d += 1) {
        const base = (Math.sin(w * 1.7 + d * 2.3) + 1) / 2;
        const level = Math.round(clamp(base * 4 + (w > 7 ? 0.8 : 0), 0, 4));
        const cell = document.createElement("i");
        cell.className = "heat-cell";
        cell.dataset.l = String(level);
        cell.title = `Week ${w + 1} · ${(level * 0.8 + 0.2).toFixed(1)}h studied`;
        frag.appendChild(cell);
      }
    }
    heatmap.appendChild(frag);
  }

  /* ------------------------------------------------------
     04 - Nudges
     ------------------------------------------------------ */
  const nudges = [
    {
      title: "You focus best 7–9pm.",
      body: "Stereochemistry review is due. 18 questions, 12 minutes. Want to start?",
      action: "Study now", snooze: "Snooze 20m",
    },
    {
      title: "Spanish is slipping.",
      body: "8 subjunctive questions are at risk of being forgotten. A 9-minute review fixes it.",
      action: "Review now", snooze: "Tonight",
    },
    {
      title: "Streak: 21 days.",
      body: "One 10-minute session keeps it alive. You're 3 questions from today's goal.",
      action: "Finish goal", snooze: "Skip today",
    },
  ];
  const lateNudge = {
    title: "It's late. Close the book.",
    body: "You've done 41 minutes. Tomorrow's session is set for 7pm. Rest is part of the plan.",
    action: "Okay, stop", snooze: "5 more min",
  };
  const nudgeCard = $("#nudgeCard");
  const nudgeTitle = $("#nudgeTitle");
  const nudgeBody = $("#nudgeBody");
  const nudgeAction = $("#nudgeAction");
  const nudgeSnooze = $("#nudgeSnooze");
  const nudgeHint = $("#nudgeHint");
  const lateToggle = $("#lateToggle");
  let nudgeIndex = 0;
  let lateMode = false;

  const paintNudge = (data, hint) => {
    nudgeCard.classList.add("is-swap");
    setTimeout(() => {
      nudgeTitle.textContent = data.title;
      nudgeBody.textContent = data.body;
      nudgeAction.textContent = data.action;
      nudgeSnooze.textContent = data.snooze;
      nudgeHint.textContent = hint;
      nudgeCard.classList.remove("is-swap");
    }, 200);
  };
  const advanceNudge = () => {
    if (lateMode) {
      paintNudge(lateNudge, "Wellbeing nudge · it also knows when to stop");
      return;
    }
    nudgeIndex = (nudgeIndex + 1) % nudges.length;
    paintNudge(nudges[nudgeIndex], `Nudge ${nudgeIndex + 1} of ${nudges.length} · it learns from what you do`);
  };
  nudgeAction.addEventListener("click", advanceNudge);
  nudgeSnooze.addEventListener("click", advanceNudge);
  lateToggle.addEventListener("change", () => {
    lateMode = lateToggle.checked;
    if (lateMode) {
      paintNudge(lateNudge, "Wellbeing nudge · it also knows when to stop");
    } else {
      paintNudge(nudges[nudgeIndex], `Nudge ${nudgeIndex + 1} of ${nudges.length} · it learns from what you do`);
    }
  });

  /* ------------------------------------------------------
     05 - Memory: retention curve + review queue
     ------------------------------------------------------ */
  const chart = {
    path: $("#retentionPath"),
    dots: $("#retentionDots"),
  };
  const X0 = 40, X1 = 500, Y0 = 220, Y1 = 20, DAYS = 30;
  const px = (day) => X0 + (day / DAYS) * (X1 - X0);
  const py = (pct) => Y0 - (pct / 100) * (Y0 - Y1);

  const decaySegment = (t0, v0, t1, v1, steps) => {
    const out = [];
    for (let i = 1; i <= steps; i += 1) {
      const u = i / steps;
      const t = t0 + (t1 - t0) * u;
      // Power-law forgetting: steep early drop, long flattening tail.
      out.push([t, v0 - (v0 - v1) * Math.pow(u, 0.45)]);
    }
    return out;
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

  const drawRetention = (mode) => {
    const data = mode === "cram" ? buildCram() : buildKing();
    const d = data.pts.map(([day, pct], i) => `${i === 0 ? "M" : "L"}${px(day).toFixed(1)},${py(pct).toFixed(1)}`).join(" ");
    chart.path.setAttribute("pathLength", "1");
    chart.path.setAttribute("d", d);
    chart.path.classList.remove("is-drawing");
    // restart the draw animation
    void chart.path.getBoundingClientRect();
    chart.path.classList.add("is-drawing");

    chart.dots.innerHTML = data.reviews
      .map(([day, value]) => `<circle cx="${px(day).toFixed(1)}" cy="${py(value).toFixed(1)}" r="4.5"><title>review</title></circle>`)
      .join("");
  };
  $$("[data-mode]").forEach((btn) => {
    btn.addEventListener("click", () => {
      $$("[data-mode]").forEach((b) => {
        const active = b === btn;
        b.classList.toggle("is-active", active);
        b.setAttribute("aria-selected", String(active));
      });
      drawRetention(btn.dataset.mode);
    });
  });
  drawRetention("king");

  const queueItems = [
    ["Cell structure", 94],
    ["Reconstruction era", 91],
    ["SN1 vs SN2", 88],
    ["Stereochemistry", 72],
    ["Integration by parts", 65],
    ["Subjunctive mood", 54],
    ["Carbocation stability", 47],
    ["Series convergence", 39],
  ].sort((a, b) => b[1] - a[1]);
  const threshold = $("#threshold");
  const outThreshold = $("#outThreshold");
  const queueList = $("#reviewQueue");
  const skipCount = $("#skipCount");
  const reviewCount = $("#reviewCount");

  const renderQueue = () => {
    const t = parseInt(threshold.value, 10);
    outThreshold.textContent = `${t}%`;
    let skipped = 0, reviewed = 0;
    queueList.innerHTML = queueItems.map(([name, mastery]) => {
      const known = mastery >= t;
      if (known) skipped += 1; else reviewed += 1;
      return `<li class="queue-item ${known ? "skipped" : "review"}">
        <span>${name}</span>
        <em>${mastery}% · ${known ? "known" : "at risk"}</em>
      </li>`;
    }).join("");
    skipCount.textContent = skipped;
    reviewCount.textContent = reviewed;
  };
  threshold.addEventListener("input", renderQueue);
  renderQueue();

  /* ------------------------------------------------------
     06 - Built to last
     ------------------------------------------------------ */
  $$("[data-lasting]").forEach((btn) => {
    btn.addEventListener("click", () => {
      $$("[data-lasting]").forEach((b) => {
        const active = b === btn;
        b.classList.toggle("is-active", active);
        b.setAttribute("aria-selected", String(active));
      });
      $$("[data-lasting-panel]").forEach((p) => { p.hidden = p.dataset.lastingPanel !== btn.dataset.lasting; });
    });
  });

  /* ------------------------------------------------------
     07 - Sovereignty
     ------------------------------------------------------ */
  $$("[data-provider]").forEach((btn) => {
    btn.addEventListener("click", () => {
      $$("[data-provider]").forEach((b) => b.classList.toggle("is-active", b === btn));
      $("#providerNote").textContent = btn.dataset.note;
    });
  });
  const keyInput = $("#keyInput");
  const keyToggle = $("#keyToggle");
  keyToggle.addEventListener("click", () => {
    const show = keyInput.type === "password";
    keyInput.type = show ? "text" : "password";
    keyToggle.textContent = show ? "Hide" : "Show";
    keyToggle.setAttribute("aria-label", show ? "Hide API key" : "Show API key");
  });

  /* ------------------------------------------------------
     Footer year
     ------------------------------------------------------ */
  $("#year").textContent = String(new Date().getFullYear());
})();
