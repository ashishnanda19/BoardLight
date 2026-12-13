// Boardlight website. No tracking, no cookies, no network calls.
(() => {
  "use strict";

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));
  const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const release = window.BOARDLIGHT_RELEASE || null;
  const prices = window.BOARDLIGHT_PRICES || null;

  // ---------- Release info ----------
  const formatBytes = (n) => n >= 1e6 ? `${(n / 1e6).toFixed(1)} MB` : `${Math.round(n / 1e3)} KB`;
  if (release) {
    const date = new Date(release.date + "T00:00:00");
    const values = {
      version: release.version,
      size: formatBytes(release.bytes),
      date: "Released " + date.toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" }),
    };
    $$("[data-release]").forEach((el) => { el.textContent = values[el.dataset.release] ?? el.textContent; });
    $("#sha").textContent = release.sha256;
    $$("a[download]").forEach((a) => { a.href = release.file; });
  }

  // ---------- Download ----------
  const ua = navigator.userAgent;
  const onMac = /Macintosh|Mac OS X/.test(ua) && !/iPhone|iPad/.test(ua) && navigator.maxTouchPoints <= 1;
  if (!onMac) {
    $("#not-mac").hidden = false;
    $$("[data-not-mac]").forEach((el) => { el.hidden = false; });
  }

  const toastEl = $("#toast");
  let toastTimer;
  const toast = (text) => {
    toastEl.textContent = text;
    toastEl.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { toastEl.hidden = true; }, 4200);
  };

  $$("a[download]").forEach((a) => a.addEventListener("click", () => {
    toast("Downloading Boardlight. Open it from your Downloads folder.");
    // From the hero, bring the install steps into view.
    if (a.hasAttribute("data-download")) {
      setTimeout(() => $("#download").scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }), 400);
    }
  }));

  $("#copy-sha").addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText($("#sha").textContent.trim());
      toast("Checksum copied");
    } catch (e) {
      toast("Select the checksum and copy it");
    }
  });

  // ---------- Word-by-word captions ----------
  const isDeva = (w) => /[ऀ-ॿ]/.test(w);

  /** Renders a caption that shows 4 words at a time with the current word highlighted. */
  function captionPlayer(el, words, { size = 4, interval = 420 } = {}) {
    let i = 0;
    let timer;
    const render = () => {
      const start = Math.floor(i / size) * size;
      el.replaceChildren(...words.slice(start, start + size).map((w, k) => {
        const span = document.createElement("span");
        span.textContent = w;
        if (isDeva(w)) span.className = "deva";
        if (start + k === i) span.classList.add("is-current");
        return span;
      }));
    };
    const play = () => {
      clearInterval(timer);
      render();
      if (reduceMotion) return;
      timer = setInterval(() => { i = (i + 1) % words.length; render(); }, interval);
    };
    return {
      set(next) { words = next; i = 0; play(); },
      start: play,
    };
  }

  const heroCaption = $(".reel--hero .caption");
  if (heroCaption) {
    const words = heroCaption.dataset.caption.split(" ");
    const player = captionPlayer(heroCaption, words);
    player.start();
  }

  // ---------- Output tabs ----------
  const tabs = $$('[role="tab"]');
  const selectTab = (tab, focus = false) => {
    tabs.forEach((t) => {
      const selected = t === tab;
      t.setAttribute("aria-selected", String(selected));
      t.tabIndex = selected ? 0 : -1;
      $("#" + t.getAttribute("aria-controls")).hidden = !selected;
    });
    if (focus) tab.focus();
  };
  tabs.forEach((tab, index) => {
    tab.addEventListener("click", () => selectTab(tab));
    tab.addEventListener("keydown", (e) => {
      if (e.key !== "ArrowRight" && e.key !== "ArrowLeft") return;
      e.preventDefault();
      const next = tabs[(index + (e.key === "ArrowRight" ? 1 : tabs.length - 1)) % tabs.length];
      selectTab(next, true);
    });
  });

  // ---------- Radio pill groups ----------
  function pillGroup(container, onChange) {
    const buttons = $$("button", container);
    const select = (button, focus = false) => {
      buttons.forEach((b) => {
        b.setAttribute("aria-checked", String(b === button));
        b.tabIndex = b === button ? 0 : -1;
      });
      if (focus) button.focus();
      onChange(button);
    };
    buttons.forEach((b, index) => {
      b.tabIndex = b.getAttribute("aria-checked") === "true" ? 0 : -1;
      b.addEventListener("click", () => select(b));
      b.addEventListener("keydown", (e) => {
        if (!["ArrowRight", "ArrowLeft", "ArrowDown", "ArrowUp"].includes(e.key)) return;
        e.preventDefault();
        const step = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : buttons.length - 1;
        select(buttons[(index + step) % buttons.length], true);
      });
    });
    return { select: (pred) => { const b = buttons.find(pred); if (b) select(b); } };
  }

  // ---------- Hinglish demo ----------
  // `_word_` marks a filler; `[2.4]` is a long pause. Technical words stay in Latin script.
  const scripts = {
    hinglish: {
      caption: "Base case ke bina recursion kabhi rukega nahi",
      transcript: "Okay toh _umm_ aaj hum recursion padhenge. _Matlab_ ek function jo khud ko call karta hai. [2.4] _Toh_ har baar problem chhoti hoti jaati hai. _Haan_ base case ke bina recursion kabhi rukega nahi.",
      lang: "hi-Latn",
    },
    hindi: {
      caption: "base case के बिना recursion कभी रुकेगा नहीं",
      transcript: "ठीक है तो _उम्म_ आज हम recursion पढ़ेंगे। _मतलब_ एक function जो ख़ुद को call करता है। [2.4] _तो_ हर बार problem छोटी होती जाती है। _हाँ_ base case के बिना recursion कभी रुकेगा नहीं।",
      lang: "hi",
    },
    english: {
      caption: "Without a base case recursion never stops",
      transcript: "Okay _umm_ today we will study recursion. _Basically_ a function that calls itself. [2.4] _So_ every time the problem gets smaller. _Yeah_ without a base case recursion never stops.",
      lang: "en",
    },
  };

  const scriptCaption = captionPlayer($("#script-caption"), scripts.hinglish.caption.split(" "), { interval: 460 });
  const transcriptEl = $("#transcript");
  const renderTranscript = (key) => {
    const s = scripts[key];
    transcriptEl.lang = s.lang;
    transcriptEl.classList.toggle("deva", key === "hindi");
    transcriptEl.replaceChildren();
    s.transcript.split(" ").forEach((token, idx) => {
      if (idx > 0) transcriptEl.append(" ");
      const pause = token.match(/^\[(\d+(?:\.\d+)?)\]$/);
      const span = document.createElement("span");
      if (pause) {
        span.className = "pause";
        span.textContent = `pause ${pause[1]}s`;
      } else if (/^_.+_[.,।]?$/.test(token)) {
        span.className = "filler";
        span.textContent = token.replace(/_/g, "");
        span.title = "Filler word";
      } else {
        span.className = "w";
        span.textContent = token;
      }
      transcriptEl.append(span);
    });
  };
  pillGroup($("#script-toggle"), (button) => {
    const key = button.dataset.script;
    scriptCaption.set(scripts[key].caption.split(" "));
    renderTranscript(key);
  });
  scriptCaption.start();
  renderTranscript("hinglish");

  const cut = $("#cut-fillers");
  const syncCut = () => transcriptEl.classList.toggle("is-cut", cut.checked);
  cut.addEventListener("change", syncCut);
  syncCut();

  // ---------- Pricing ----------
  const detectCurrency = () => {
    const tz = Intl.DateTimeFormat().resolvedOptions().timeZone || "";
    const langs = navigator.languages || [navigator.language || ""];
    return tz === "Asia/Kolkata" || tz === "Asia/Calcutta" || langs.some((l) => /-IN$/i.test(l)) ? "inr" : "usd";
  };
  const state = { currency: detectCurrency(), period: "monthly" };
  const money = (amount, currency) =>
    (currency === "inr" ? "₹" : "$") + Number(amount).toLocaleString(currency === "inr" ? "en-IN" : "en-US", { maximumFractionDigits: 0 });

  const yearlySaving = (p) => (p.monthly && p.yearly ? Math.round((1 - p.yearly / (p.monthly * 12)) * 100) : null);

  function renderPlans() {
    if (!prices) return;
    const plansEl = $("#plans");
    plansEl.replaceChildren(...prices.plans.map((plan) => {
      const p = plan[state.currency];
      let amount, suffix, note = "";
      if (plan.billing === "free") { amount = 0; suffix = "forever"; }
      else if (plan.billing === "once") { amount = p.once; suffix = "once"; note = "One-time licence"; }
      else if (state.period === "yearly" && p.yearly) { amount = p.yearly; suffix = "/year"; note = `Save ${yearlySaving(p)}% vs monthly`; }
      else { amount = p.monthly; suffix = "/month"; note = plan.seats > 1 ? `For ${plan.seats} teachers` : ""; }

      const card = document.createElement("article");
      card.className = "card plan" + (plan.recommended ? " plan--recommended" : "");
      card.setAttribute("aria-label", `${plan.name} plan`);
      const features = plan.features
        .map((f) => f.replace("₹349/month", state.currency === "inr" ? "₹349/month" : "$7/month"))
        .map((f) => `<li>${f.replace("हिंदी", '<span lang="hi" class="deva">हिंदी</span>')}</li>`).join("");
      const cta = plan.id === "free"
        ? `<a class="btn btn--primary" href="${release ? release.file : "downloads/Boardlight.dmg"}" download="Boardlight.dmg">Download free</a>`
        : `<span class="btn btn--secondary" aria-disabled="true">Opens with 1.0</span>`;
      card.innerHTML = `
        ${plan.recommended ? '<span class="chip chip--highlight plan__badge">★ Most popular</span>' : ""}
        <div>
          <h3 class="h3">${plan.name}</h3>
          <p class="plan__tagline">${plan.tagline}</p>
        </div>
        <p class="price">${money(amount, state.currency)}<small>${suffix}</small></p>
        <p class="plan__note">${note}</p>
        <hr>
        <ul>${features}</ul>
        ${cta}`;
      return card;
    }));

    const pack = prices.creditPack;
    $("#pack-title").textContent = `Need more AI lectures? ${pack.credits} credits for ${money(pack[state.currency], state.currency)}.`;
    const pro = prices.plans.find((p) => p.id === "pro");
    if (pro) $("#yearly-saving").textContent = `save ${yearlySaving(pro[state.currency])}%`;

    // Wire the new download link in the Free card.
    $$("#plans a[download]").forEach((a) => a.addEventListener("click", () => toast("Downloading Boardlight. Open it from your Downloads folder.")));
  }

  const currencyGroup = pillGroup($("#currency-toggle"), (b) => { state.currency = b.dataset.currency; renderPlans(); });
  pillGroup($("#period-toggle"), (b) => { state.period = b.dataset.period; renderPlans(); });
  currencyGroup.select((b) => b.dataset.currency === state.currency);
  renderPlans();
})();
