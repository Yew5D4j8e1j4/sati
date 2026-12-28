// Sati Interactive Documentation Engine (Zero dependencies, file:// safe)
(function () {
  "use strict";

  const DOCS = window.SATI_DOCS || { guide: [], verbose: [], apiCategories: [] };

  // State
  const state = {
    pillar: "guide",
    pageId: "",
    symbolHighlight: "",
    apiVis: "all",       // all | public | private
    apiPlat: "all",      // all | All | Linux | Windows | Android
    apiKind: "all",      // all | proc | struct | enum | union | bit_set | const | shader | jni
    apiFilter: "",
    searchScope: "all",
    searchIndex: [],
    searchMatches: [],
    searchSel: 0,
  };

  // DOM refs
  const $sidebar = document.getElementById("sidebar");
  const $sidebarContent = document.getElementById("sidebar-content");
  const $content = document.getElementById("content");
  const $tocList = document.getElementById("toc-list");
  const $searchModal = document.getElementById("search-modal");
  const $searchInput = document.getElementById("search-input");
  const $searchResults = document.getElementById("search-results");
  const $searchMeta = document.getElementById("search-meta");
  const $themeToggle = document.getElementById("theme-toggle");

  // --- Utilities ---
  function esc(str) {
    return String(str ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function highlightOdin(code) {
    let s = esc(code);
    // Split comments & strings out safely via token scan
    const out = [];
    const re = /(\/\/[^\n]*|"(?:\\.|[^"\\])*"|`[^`]*`|\b(?:package|import|proc|struct|enum|union|bit_set|distinct|if|else|for|in|switch|case|return|defer|when|where|cast|transmute|context|true|false|nil|or_return|or_else|do|break|continue|fallthrough|foreign|using|map|dynamic|matrix)\b|\b(?:bool|int|uint|i8|i16|i32|i64|u8|u16|u32|u64|f32|f64|string|cstring|rune|byte|rawptr|uintptr|RGBA|Color|Box_Config|Context|ID|Element_ID|Response|Window_Options|Frame_Rate|GPU_Preference|Font|Image_Handle|Bounds|Insets|Corners|Border|Shadow|Gradient|Axis_Sizing)\b|\b0x[0-9a-fA-F_]+\b|\b\d+(?:\.\d+)?\b)/g;
    let last = 0;
    let m;
    while ((m = re.exec(s)) !== null) {
      if (m.index > last) out.push(s.slice(last, m.index));
      const t = m[0];
      let cls = "";
      if (t.startsWith("//")) cls = "tok-cmt";
      else if (t.startsWith('"') || t.startsWith("`")) cls = "tok-str";
      else if (/^(0x|\d)/.test(t)) cls = "tok-num";
      else if (/^[A-Z]|^(?:bool|int|uint|i8|i16|i32|i64|u8|u16|u32|u64|f32|f64|string|cstring|rune|byte|rawptr|uintptr)$/.test(t)) cls = "tok-type";
      else cls = "tok-kw";
      out.push(`<span class="${cls}">${t}</span>`);
      last = re.lastIndex;
    }
    if (last < s.length) out.push(s.slice(last));
    return out.join("");
  }

  function copyText(txt, btn) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(txt).then(() => flashCopy(btn)).catch(() => fallbackCopy(txt, btn));
    } else {
      fallbackCopy(txt, btn);
    }
  }
  function fallbackCopy(txt, btn) {
    const ta = document.createElement("textarea");
    ta.value = txt;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    try { document.execCommand("copy"); } catch (_) {}
    document.body.removeChild(ta);
    flashCopy(btn);
  }
  function flashCopy(btn) {
    if (!btn) return;
    const prev = btn.textContent;
    btn.textContent = "Copied";
    setTimeout(() => { btn.textContent = prev; }, 1200);
  }

  // Render helper exposed to content modules via window.SATI_RENDER
  function renderCodeBlock(code, lang = "odin", title = "") {
    const id = "cb_" + Math.random().toString(36).slice(2, 9);
    const body = lang === "odin" ? highlightOdin(code) : esc(code);
    return `
      <div class="code-block">
        <div class="code-header">
          <span class="code-lang">${esc(title || lang)}</span>
          <button class="copy-btn" data-copy-target="${id}">Copy</button>
        </div>
        <pre id="${id}"><code>${body}</code></pre>
      </div>`;
  }

  function renderCaseTabs(cases) {
    if (!cases || !cases.length) return "";
    const gid = "ct_" + Math.random().toString(36).slice(2, 9);
    const btns = cases.map((c, idx) =>
      `<button class="case-tab-btn${idx === 0 ? " active" : ""}" data-case-group="${gid}" data-case-idx="${idx}">${esc(c.label)}</button>`
    ).join("");
    const panels = cases.map((c, idx) => {
      const cid = `${gid}_code_${idx}`;
      const lang = c.lang || "odin";
      const codeHtml = lang === "odin" ? highlightOdin(c.code || "") : esc(c.code || "");
      return `
        <div class="case-panel" data-case-panel="${gid}" data-case-idx="${idx}" style="display:${idx === 0 ? "block" : "none"}">
          ${c.note ? `<div class="case-note">${c.note}</div>` : ""}
          <pre id="${cid}"><code>${codeHtml}</code></pre>
        </div>`;
    }).join("");
    return `
      <div class="case-tabs" data-group="${gid}">
        <div class="case-tab-bar">
          <div class="case-tab-buttons">${btns}</div>
          <button class="copy-btn" data-copy-case="${gid}">Copy</button>
        </div>
        ${panels}
      </div>`;
  }

  window.SATI_RENDER = { esc, highlightOdin, renderCodeBlock, renderCaseTabs };

  // --- Theme ---
  function initTheme() {
    let saved = "light";
    try { saved = localStorage.getItem("sati_docs_theme") || (window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light"); } catch (_) {}
    applyTheme(saved);
  }
  function applyTheme(t) {
    document.documentElement.setAttribute("data-theme", t);
    $themeToggle.textContent = t === "dark" ? "☀" : "☾";
    try { localStorage.setItem("sati_docs_theme", t); } catch (_) {}
  }
  $themeToggle.addEventListener("click", () => {
    const cur = document.documentElement.getAttribute("data-theme") === "dark" ? "light" : "dark";
    applyTheme(cur);
  });

  // --- Build Search Index ---
  function buildSearchIndex() {
    const idx = [];
    for (const g of DOCS.guide) {
      idx.push({
        scope: "guide",
        title: g.title,
        sub: g.summary || "",
        haystack: (g.title + " " + (g.summary || "") + " " + (g.keywords || "")).toLowerCase(),
        hash: `#guide/${g.id}`,
        badge: "Guide",
      });
    }
    for (const v of DOCS.verbose) {
      idx.push({
        scope: "verbose",
        title: `${v.num}. ${v.title}`,
        sub: v.summary || "",
        haystack: (v.title + " " + (v.summary || "") + " " + (v.keywords || "")).toLowerCase(),
        hash: `#verbose/${v.id}`,
        badge: `Ch ${v.num}`,
      });
    }
    let totalSyms = 0;
    for (const cat of DOCS.apiCategories) {
      idx.push({
        scope: "api",
        title: cat.title,
        sub: cat.summary || "",
        haystack: (cat.title + " " + (cat.summary || "")).toLowerCase(),
        hash: `#api/${cat.id}`,
        badge: "Category",
      });
      for (const s of cat.items || []) {
        totalSyms++;
        idx.push({
          scope: "api",
          title: s.name,
          sub: `${s.kind} · ${s.file}:${s.line}${s.doc ? " — " + s.doc : ""}`,
          haystack: (s.name + " " + s.file + " " + (s.doc || "") + " " + (s.sig || "") + " " + cat.title).toLowerCase(),
          hash: `#api/${cat.id}/${encodeURIComponent(s.name)}`,
          badge: s.private ? "private" : "public",
          badgeCls: s.private ? "priv" : "pub",
          kind: s.kind,
        });
      }
    }
    state.searchIndex = idx;
    const ph = document.querySelector(".search-placeholder");
    if (ph) ph.textContent = `Search guide, 14 deep-dives, and ${totalSyms.toLocaleString()} symbols…`;
  }

  // --- Routing ---
  function parseHash() {
    const raw = (location.hash || "").replace(/^#/, "");
    if (!raw) {
      return { pillar: "guide", pageId: DOCS.guide[0]?.id || "overview", sym: "" };
    }
    const parts = raw.split("/");
    const pillar = ["guide", "verbose", "api"].includes(parts[0]) ? parts[0] : "guide";
    let pageId = parts[1] || "";
    const sym = parts[2] ? decodeURIComponent(parts.slice(2).join("/")) : "";
    if (!pageId) {
      if (pillar === "guide") pageId = DOCS.guide[0]?.id || "";
      else if (pillar === "verbose") pageId = DOCS.verbose[0]?.id || "";
      else pageId = "overview";
    }
    return { pillar, pageId, sym };
  }

  function navigate(hash) {
    if (location.hash === hash) renderRoute();
    else location.hash = hash;
  }

  function renderRoute() {
    const { pillar, pageId, sym } = parseHash();
    state.pillar = pillar;
    state.pageId = pageId;
    state.symbolHighlight = sym;

    document.querySelectorAll(".pillar-tab").forEach((b) => {
      b.classList.toggle("active", b.dataset.pillar === pillar);
    });

    renderSidebar();
    if (pillar === "guide") renderGuidePage(pageId);
    else if (pillar === "verbose") renderVerbosePage(pageId);
    else renderApiPage(pageId, sym);

    buildToc();
    bindInteractiveWidgets();

    if (sym) {
      const target = document.getElementById("sym-" + cssSafe(sym));
      if (target) {
        target.classList.add("open", "highlight");
        setTimeout(() => target.scrollIntoView({ behavior: "smooth", block: "center" }), 30);
      }
    } else {
      window.scrollTo(0, 0);
    }
    $sidebar.classList.remove("open");
  }

  function cssSafe(name) {
    return String(name).replace(/[^A-Za-z0-9_-]/g, "_");
  }

  // --- Sidebar ---
  function renderSidebar() {
    let html = "";
    if (state.pillar === "guide") {
      html += `<div class="sidebar-group"><div class="sidebar-group-title">General Guide</div>`;
      for (const g of DOCS.guide) {
        html += `<a class="sidebar-link${g.id === state.pageId ? " active" : ""}" href="#guide/${g.id}"><span>${esc(g.title)}</span></a>`;
      }
      html += `</div>`;
    } else if (state.pillar === "verbose") {
      const groups = {};
      for (const v of DOCS.verbose) {
        const g = v.group || "Architecture";
        (groups[g] = groups[g] || []).push(v);
      }
      for (const [gname, list] of Object.entries(groups)) {
        html += `<div class="sidebar-group"><div class="sidebar-group-title">${esc(gname)}</div>`;
        for (const v of list) {
          html += `<a class="sidebar-link${v.id === state.pageId ? " active" : ""}" href="#verbose/${v.id}"><span>${v.num}. ${esc(v.shortTitle || v.title)}</span></a>`;
        }
        html += `</div>`;
      }
    } else {
      html += `<div class="sidebar-group"><div class="sidebar-group-title">Overview</div>`;
      html += `<a class="sidebar-link${state.pageId === "overview" ? " active" : ""}" href="#api/overview"><span>All Categories (SDL3 Index)</span></a></div>`;
      const groups = {};
      for (const cat of DOCS.apiCategories) {
        const g = cat.group || "API";
        (groups[g] = groups[g] || []).push(cat);
      }
      for (const [gname, list] of Object.entries(groups)) {
        html += `<div class="sidebar-group"><div class="sidebar-group-title">${esc(gname)}</div>`;
        for (const cat of list) {
          const count = (cat.items || []).length;
          html += `<a class="sidebar-link${cat.id === state.pageId ? " active" : ""}" href="#api/${cat.id}"><span>${esc(cat.title)}</span><span class="sidebar-count">${count}</span></a>`;
        }
        html += `</div>`;
      }
    }
    $sidebarContent.innerHTML = html;
  }

  // --- Guide & Verbose Rendering ---
  function renderGuidePage(id) {
    const idx = DOCS.guide.findIndex((g) => g.id === id);
    const page = DOCS.guide[idx >= 0 ? idx : 0];
    if (!page) { $content.innerHTML = "<h1>Guide not loaded</h1>"; return; }
    const prev = idx > 0 ? DOCS.guide[idx - 1] : null;
    const next = idx >= 0 && idx + 1 < DOCS.guide.length ? DOCS.guide[idx + 1] : null;
    $content.innerHTML = `
      <h1>${esc(page.title)}</h1>
      ${page.summary ? `<p class="lead">${page.summary}</p>` : ""}
      ${typeof page.render === "function" ? page.render(window.SATI_RENDER) : (page.html || "")}
      ${renderPager(prev ? `#guide/${prev.id}` : null, prev?.title, next ? `#guide/${next.id}` : null, next?.title)}
    `;
  }

  function renderVerbosePage(id) {
    const idx = DOCS.verbose.findIndex((v) => v.id === id);
    const page = DOCS.verbose[idx >= 0 ? idx : 0];
    if (!page) { $content.innerHTML = "<h1>Chapter not loaded</h1>"; return; }
    const prev = idx > 0 ? DOCS.verbose[idx - 1] : null;
    const next = idx >= 0 && idx + 1 < DOCS.verbose.length ? DOCS.verbose[idx + 1] : null;
    const filesHtml = (page.files || []).map((f) => `<span class="badge">${esc(f)}</span>`).join(" ");
    $content.innerHTML = `
      <h1>${page.num}. ${esc(page.title)}</h1>
      ${filesHtml ? `<div style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:14px">${filesHtml}</div>` : ""}
      ${page.summary ? `<p class="lead">${page.summary}</p>` : ""}
      ${typeof page.render === "function" ? page.render(window.SATI_RENDER) : (page.html || "")}
      ${renderPager(prev ? `#verbose/${prev.id}` : null, prev ? `${prev.num}. ${prev.title}` : null, next ? `#verbose/${next.id}` : null, next ? `${next.num}. ${next.title}` : null)}
    `;
  }

  function renderPager(prevHref, prevTitle, nextHref, nextTitle) {
    if (!prevHref && !nextHref) return "";
    return `
      <div class="pager">
        ${prevHref ? `<a href="${prevHref}"><span class="pager-label">Previous</span><span class="pager-title">← ${esc(prevTitle)}</span></a>` : `<span></span>`}
        ${nextHref ? `<a href="${nextHref}" style="text-align:right"><span class="pager-label">Next</span><span class="pager-title">${esc(nextTitle)} →</span></a>` : `<span></span>`}
      </div>`;
  }

  // --- API Reference Rendering ---
  function renderApiPage(catId, highlightSym) {
    if (catId === "overview") {
      let totalPub = 0, totalPriv = 0;
      for (const c of DOCS.apiCategories) {
        for (const it of c.items || []) {
          if (it.private) totalPriv++; else totalPub++;
        }
      }
      const groups = {};
      for (const c of DOCS.apiCategories) {
        const g = c.group || "API";
        (groups[g] = groups[g] || []).push(c);
      }
      let sections = "";
      for (const [gname, cats] of Object.entries(groups)) {
        sections += `<h2 id="cat-${cssSafe(gname)}">${esc(gname)}</h2><div class="api-summary-grid">`;
        for (const c of cats) {
          const items = c.items || [];
          const pubC = items.filter((x) => !x.private).length;
          const privC = items.length - pubC;
          sections += `
            <a class="api-cat-card" href="#api/${c.id}">
              <div class="api-cat-card-title">
                <span>${esc(c.title)}</span>
                <span class="badge">${items.length}</span>
              </div>
              <p class="api-cat-card-desc">${esc(c.summary || "")}</p>
              <div style="margin-top:8px;display:flex;gap:6px">
                <span class="badge pub">${pubC} public</span>
                ${privC ? `<span class="badge priv">${privC} private</span>` : ""}
              </div>
            </a>`;
        }
        sections += `</div>`;
      }
      $content.innerHTML = `
        <h1>API Reference by Category</h1>
        <p class="lead">Complete, source-verified index of all <strong>${(totalPub + totalPriv).toLocaleString()}</strong> symbols across Sati's 54 Odin files, 6 GLSL shaders, and 4 Android Java bridge classes (<strong>${totalPub.toLocaleString()} public</strong> · <strong>${totalPriv.toLocaleString()} private</strong>).</p>
        <div class="callout tip">
          <div class="callout-title">Navigation Tips</div>
          <p>Press <kbd>/</kbd> anywhere to fuzzy-search every proc, struct, enum, union, shader, and JNI method. Inside any category, toggle <strong>Public / Private</strong>, <strong>Platform</strong>, and <strong>Kind</strong> filters, or click any symbol row to inspect its exact signature, fields, cases, and source location.</p>
        </div>
        ${sections}
      `;
      return;
    }

    const cat = DOCS.apiCategories.find((c) => c.id === catId) || DOCS.apiCategories[0];
    if (!cat) { $content.innerHTML = "<h1>Category not found</h1>"; return; }

    const items = cat.items || [];
    const verboseLink = cat.verboseId
      ? `<a class="badge kind" href="#verbose/${cat.verboseId}">Read Verbose Deep-Dive →</a>`
      : "";

    $content.innerHTML = `
      <h1>${esc(cat.title)}</h1>
      <div style="display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-bottom:12px">
        <span class="badge">${items.length} symbols</span>
        ${verboseLink}
      </div>
      <p class="lead">${esc(cat.summary || "")}</p>
      ${cat.introHtml ? `<div class="api-cat-intro">${cat.introHtml}</div>` : ""}
      ${cat.cases ? renderCaseTabs(cat.cases) : ""}

      <div class="api-toolbar">
        <input id="api-filter-input" class="api-filter-input" type="text" placeholder="Filter ${items.length} symbols in ${esc(cat.title)}…" value="${esc(state.apiFilter)}">
        <div class="pill-group" data-filter="vis">
          <button class="pill${state.apiVis === "all" ? " active" : ""}" data-val="all">All</button>
          <button class="pill${state.apiVis === "public" ? " active" : ""}" data-val="public">Public</button>
          <button class="pill${state.apiVis === "private" ? " active" : ""}" data-val="private">Private</button>
        </div>
        <div class="pill-group" data-filter="plat">
          <button class="pill${state.apiPlat === "all" ? " active" : ""}" data-val="all">All OS</button>
          <button class="pill${state.apiPlat === "Linux" ? " active" : ""}" data-val="Linux">Linux</button>
          <button class="pill${state.apiPlat === "Windows" ? " active" : ""}" data-val="Windows">Windows</button>
          <button class="pill${state.apiPlat === "Android" ? " active" : ""}" data-val="Android">Android</button>
        </div>
        <div class="pill-group" data-filter="kind">
          <button class="pill${state.apiKind === "all" ? " active" : ""}" data-val="all">All Kinds</button>
          <button class="pill${state.apiKind === "proc" ? " active" : ""}" data-val="proc">Proc</button>
          <button class="pill${state.apiKind === "struct" ? " active" : ""}" data-val="struct">Struct</button>
          <button class="pill${state.apiKind === "enum" ? " active" : ""}" data-val="enum">Enum</button>
          <button class="pill${state.apiKind === "const" ? " active" : ""}" data-val="const">Const</button>
        </div>
      </div>

      <div id="api-list-meta" style="font-size:12.5px;color:var(--ink-muted);margin-bottom:10px"></div>
      <div id="api-symbol-list"></div>
    `;

    renderApiSymbolList(cat, highlightSym);

    const fInput = document.getElementById("api-filter-input");
    fInput.addEventListener("input", () => {
      state.apiFilter = fInput.value;
      renderApiSymbolList(cat, "");
    });
    document.querySelectorAll(".api-toolbar .pill-group").forEach((grp) => {
      grp.addEventListener("click", (e) => {
        const btn = e.target.closest(".pill");
        if (!btn) return;
        const ftype = grp.dataset.filter;
        const val = btn.dataset.val;
        if (ftype === "vis") state.apiVis = val;
        else if (ftype === "plat") state.apiPlat = val;
        else if (ftype === "kind") state.apiKind = val;
        grp.querySelectorAll(".pill").forEach((p) => p.classList.toggle("active", p === btn));
        renderApiSymbolList(cat, "");
      });
    });
  }

  function renderApiSymbolList(cat, highlightSym) {
    const q = state.apiFilter.trim().toLowerCase();
    const list = (cat.items || []).filter((s) => {
      if (state.apiVis === "public" && s.private) return false;
      if (state.apiVis === "private" && !s.private) return false;
      if (state.apiPlat !== "all") {
        const pl = s.platform || "All";
        if (pl !== "All" && !pl.includes(state.apiPlat)) return false;
      }
      if (state.apiKind !== "all") {
        if (state.apiKind === "enum") {
          if (!["enum", "union", "bit_set", "type"].includes(s.kind)) return false;
        } else if (s.kind !== state.apiKind) {
          return false;
        }
      }
      if (q) {
        const hay = (s.name + " " + (s.doc || "") + " " + (s.sig || "") + " " + s.file).toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    const $meta = document.getElementById("api-list-meta");
    const $list = document.getElementById("api-symbol-list");
    $meta.textContent = `Showing ${list.length} of ${(cat.items || []).length} symbols`;

    if (!list.length) {
      $list.innerHTML = `<div class="callout"><p>No symbols match the current filter.</p></div>`;
      return;
    }

    // Group by file for clean SDL-style readability
    const htmlParts = [];
    for (const s of list) {
      const openByDefault = (highlightSym && s.name === highlightSym) || (!s.private && list.length <= 25);
      const visBadge = s.private
        ? `<span class="badge priv">private</span>`
        : `<span class="badge pub">public</span>`;
      const deferBadge = s.deferred
        ? `<span class="badge defer">${esc(s.deferred)}</span>`
        : "";
      const platBadge = s.platform && s.platform !== "All"
        ? `<span class="badge plat">${esc(s.platform)}</span>`
        : "";
      const sigId = "sig_" + cssSafe(s.name + "_" + s.line);
      const sigLang = s.kind === "shader" ? "glsl" : (s.kind === "jni" || s.kind === "method" ? "java" : "odin");
      const sigCode = sigLang === "odin" ? highlightOdin(s.sig || "") : esc(s.sig || "");

      let extraHtml = "";
      if (s.details) extraHtml += `<div class="symbol-details">${s.details}</div>`;
      if (s.cases) extraHtml += renderCaseTabs(s.cases);
      if (s.example) extraHtml += renderCodeBlock(s.example, sigLang, "Example");

      htmlParts.push(`
        <div class="symbol-card${openByDefault ? " open" : ""}" id="sym-${cssSafe(s.name)}">
          <div class="symbol-head">
            <div class="symbol-title-wrap">
              <span class="symbol-name">${esc(s.name)}</span>
              <span class="badge kind">${esc(s.kind)}</span>
              ${visBadge}
              ${deferBadge}
              ${platBadge}
            </div>
            <span class="symbol-loc">${esc(s.file)}:${s.line}</span>
          </div>
          <div class="symbol-body">
            <div class="symbol-sig">
              <div class="code-header">
                <span class="code-lang">${esc(s.file)}:${s.line}</span>
                <button class="copy-btn" data-copy-target="${sigId}">Copy</button>
              </div>
              <pre id="${sigId}"><code>${sigCode}</code></pre>
            </div>
            <div class="symbol-desc">${s.doc ? esc(s.doc) : `<span style="color:var(--ink-muted)">Internal ${esc(s.kind)} in <code>${esc(s.file)}</code>.</span>`}</div>
            ${extraHtml}
          </div>
        </div>
      `);
    }
    $list.innerHTML = htmlParts.join("");
  }

  // --- TOC ---
  function buildToc() {
    const headings = $content.querySelectorAll("h2, h3");
    if (!headings.length) { $tocList.innerHTML = ""; return; }
    const parts = [];
    headings.forEach((h, i) => {
      if (!h.id) h.id = "sec-" + i + "-" + cssSafe(h.textContent.slice(0, 32));
      parts.push(`<a href="javascript:void(0)" data-scroll-to="${h.id}" class="${h.tagName === "H3" ? "sub" : ""}">${esc(h.textContent)}</a>`);
    });
    $tocList.innerHTML = parts.join("");
  }

  // --- Event Delegation ---
  document.addEventListener("click", (e) => {
    const tab = e.target.closest(".pillar-tab");
    if (tab) {
      const p = tab.dataset.pillar;
      if (p === "guide") navigate("#guide/" + (DOCS.guide[0]?.id || "overview"));
      else if (p === "verbose") navigate("#verbose/" + (DOCS.verbose[0]?.id || "lifecycle"));
      else navigate("#api/overview");
      return;
    }

    const symHead = e.target.closest(".symbol-head");
    if (symHead) {
      symHead.parentElement.classList.toggle("open");
      return;
    }

    const caseBtn = e.target.closest(".case-tab-btn");
    if (caseBtn) {
      const g = caseBtn.dataset.caseGroup;
      const idx = caseBtn.dataset.caseIdx;
      document.querySelectorAll(`.case-tab-btn[data-case-group="${g}"]`).forEach((b) => {
        b.classList.toggle("active", b.dataset.caseIdx === idx);
      });
      document.querySelectorAll(`.case-panel[data-case-panel="${g}"]`).forEach((p) => {
        p.style.display = p.dataset.caseIdx === idx ? "block" : "none";
      });
      return;
    }

    const copyBtn = e.target.closest(".copy-btn");
    if (copyBtn) {
      if (copyBtn.dataset.copyTarget) {
        const el = document.getElementById(copyBtn.dataset.copyTarget);
        if (el) copyText(el.textContent, copyBtn);
      } else if (copyBtn.dataset.copyCase) {
        const g = copyBtn.dataset.copyCase;
        const activeBtn = document.querySelector(`.case-tab-btn.active[data-case-group="${g}"]`);
        const idx = activeBtn ? activeBtn.dataset.caseIdx : "0";
        const el = document.getElementById(`${g}_code_${idx}`);
        if (el) copyText(el.textContent, copyBtn);
      }
      return;
    }

    const tocLink = e.target.closest("[data-scroll-to]");
    if (tocLink) {
      const target = document.getElementById(tocLink.dataset.scrollTo);
      if (target) target.scrollIntoView({ behavior: "smooth", block: "start" });
      return;
    }
  });

  document.getElementById("menu-toggle").addEventListener("click", () => {
    $sidebar.classList.toggle("open");
  });

  // --- Global Fuzzy Search ---
  function openSearch() {
    $searchModal.classList.remove("hidden");
    $searchInput.focus();
    $searchInput.select();
    runSearch();
  }
  function closeSearch() {
    $searchModal.classList.add("hidden");
  }
  function runSearch() {
    const q = $searchInput.value.trim().toLowerCase();
    const tokens = q ? q.split(/\s+/) : [];
    const results = [];
    for (const item of state.searchIndex) {
      if (state.searchScope !== "all" && item.scope !== state.searchScope) continue;
      if (!tokens.length) {
        if (item.scope !== "api" || item.badge === "Category") results.push({ item, score: 1 });
        continue;
      }
      let ok = true;
      let score = 0;
      const tLow = item.title.toLowerCase();
      for (const tok of tokens) {
        if (!item.haystack.includes(tok)) { ok = false; break; }
        if (tLow === tok) score += 100;
        else if (tLow.startsWith(tok)) score += 50;
        else if (tLow.includes(tok)) score += 25;
        else score += 5;
      }
      if (ok) {
        if (item.badge === "public") score += 4;
        if (item.scope === "guide" || item.scope === "verbose") score += 6;
        results.push({ item, score });
      }
    }
    results.sort((a, b) => b.score - a.score);
    state.searchMatches = results.slice(0, 60);
    state.searchSel = 0;
    $searchMeta.textContent = q
      ? `${results.length} matches${results.length > 60 ? " (showing top 60)" : ""} · Enter to open · Esc to close`
      : `Quick jump · Type any proc, struct, shader, or concept`;
    renderSearchResults();
  }

  function renderSearchResults() {
    if (!state.searchMatches.length) {
      $searchResults.innerHTML = `<div style="padding:20px;text-align:center;color:var(--ink-muted)">No matches found.</div>`;
      return;
    }
    $searchResults.innerHTML = state.searchMatches.map((m, i) => `
      <a class="search-item${i === state.searchSel ? " selected" : ""}" href="${m.item.hash}" data-search-idx="${i}">
        <div class="search-item-main">
          <div class="search-item-title">${m.item.scope === "api" && m.item.badge !== "Category" ? `<code>${esc(m.item.title)}</code>` : esc(m.item.title)}</div>
          <div class="search-item-sub">${esc(m.item.sub)}</div>
        </div>
        <span class="badge ${m.item.badgeCls || "kind"}">${esc(m.item.badge)}</span>
      </a>
    `).join("");
  }

  document.getElementById("search-trigger").addEventListener("click", openSearch);
  document.getElementById("search-close").addEventListener("click", closeSearch);
  $searchModal.addEventListener("click", (e) => { if (e.target === $searchModal) closeSearch(); });
  $searchInput.addEventListener("input", runSearch);
  $searchResults.addEventListener("click", (e) => {
    const it = e.target.closest(".search-item");
    if (it) closeSearch();
  });
  document.getElementById("search-scope-pills").addEventListener("click", (e) => {
    const p = e.target.closest(".pill");
    if (!p) return;
    state.searchScope = p.dataset.scope;
    document.querySelectorAll("#search-scope-pills .pill").forEach((b) => b.classList.toggle("active", b === p));
    runSearch();
  });

  document.addEventListener("keydown", (e) => {
    if ((e.key === "/" || (e.key.toLowerCase() === "k" && (e.ctrlKey || e.metaKey))) &&
        document.activeElement.tagName !== "INPUT" && document.activeElement.tagName !== "TEXTAREA") {
      e.preventDefault();
      openSearch();
      return;
    }
    if ($searchModal.classList.contains("hidden")) return;
    if (e.key === "Escape") { closeSearch(); return; }
    if (e.key === "ArrowDown") {
      e.preventDefault();
      state.searchSel = Math.min(state.searchSel + 1, Math.max(0, state.searchMatches.length - 1));
      renderSearchResults();
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      state.searchSel = Math.max(state.searchSel - 1, 0);
      renderSearchResults();
    } else if (e.key === "Enter" && state.searchMatches[state.searchSel]) {
      e.preventDefault();
      const target = state.searchMatches[state.searchSel].item.hash;
      closeSearch();
      navigate(target);
    }
  });

  // --- Interactive Diagrams mounted in Verbose Deep-Dive chapters ---
  function bindInteractiveWidgets() {
    mountColorLab();
    mountFramePipeline();
    mountDmabufRing();
    mountBoxScopingViz();
  }

  function srgbToLinear(c) {
    return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  }
  function linearToSrgb(c) {
    return c <= 0.0031308 ? c * 12.92 : 1.055 * Math.pow(c, 1.0 / 2.4) - 0.055;
  }

  function mountColorLab() {
    const el = document.getElementById("widget-color-lab");
    if (!el) return;
    const fgInput = el.querySelector("#cl-fg");
    const bgInput = el.querySelector("#cl-bg");
    const alphaInput = el.querySelector("#cl-alpha");
    const alphaVal = el.querySelector("#cl-alpha-val");
    const outCode = el.querySelector("#cl-code");
    const linBar = el.querySelector("#cl-linear-bar");
    const srgbBar = el.querySelector("#cl-srgb-bar");

    function hexToRgb(hex) {
      const v = parseInt(hex.replace("#", ""), 16);
      return [(v >> 16) & 255, (v >> 8) & 255, v & 255];
    }
    function rgbCss(r, g, b) {
      return `rgb(${Math.round(r * 255)}, ${Math.round(g * 255)}, ${Math.round(b * 255)})`;
    }
    function update() {
      const [fr, fg, fb] = hexToRgb(fgInput.value);
      const [br, bg, bb] = hexToRgb(bgInput.value);
      const a = parseFloat(alphaInput.value);
      alphaVal.textContent = a.toFixed(2);

      const lf = [srgbToLinear(fr / 255), srgbToLinear(fg / 255), srgbToLinear(fb / 255)];
      const lb = [srgbToLinear(br / 255), srgbToLinear(bg / 255), srgbToLinear(bb / 255)];

      // Linear premultiplied blend (what Sati computes)
      const mixLin = [0, 1, 2].map((i) => linearToSrgb(lf[i] * a + lb[i] * (1 - a)));
      // Naive sRGB blend (produces dark fringes on saturated complements like red over green)
      const mixSrgb = [
        (fr / 255) * a + (br / 255) * (1 - a),
        (fg / 255) * a + (bg / 255) * (1 - a),
        (fb / 255) * a + (bb / 255) * (1 - a),
      ];

      linBar.style.background = rgbCss(mixLin[0], mixLin[1], mixLin[2]);
      srgbBar.style.background = rgbCss(mixSrgb[0], mixSrgb[1], mixSrgb[2]);
      outCode.textContent =
`// Plain sRGB ${fgInput.value.toUpperCase()} at alpha ${a.toFixed(2)} (Qt / CSS ARGB32_Premultiplied parity)
c1 := sati.color_hex(0x${fgInput.value.replace("#", "")}, ${a.toFixed(2)})
c2 := sati.rgba8(${fr}, ${fg}, ${fb}, ${Math.round(a * 255)})
c3 := sati.RGBA{${(fr/255).toFixed(4)}, ${(fg/255).toFixed(4)}, ${(fb/255).toFixed(4)}, ${a.toFixed(4)}}
// Premultiplied sRGB sent to CPU & Vulkan blender:
// (${((fr/255)*a).toFixed(4)}, ${((fg/255)*a).toFixed(4)}, ${((fb/255)*a).toFixed(4)}, ${a.toFixed(4)})`;
    }
    fgInput.addEventListener("input", update);
    bgInput.addEventListener("input", update);
    alphaInput.addEventListener("input", update);
    update();
  }

  function mountFramePipeline() {
    const el = document.getElementById("widget-frame-pipeline");
    if (!el) return;
    const stages = [
      { name: "1. Wait / Wake", desc: "Blocks in poll/epoll/MsgWait/Choreographer with 0% CPU when idle in .OnDemand or .LowLatency. Wakes on input, frame_wake_at_ns (schedule_frame_in), or compositor frame callback." },
      { name: "2. Late Input Sample", desc: "In .LowLatency mode, drains the latest pointer/touch events right before frame build (instead of processing stale events from last vblank), cutting drag latency by a full frame." },
      { name: "3. Build UI + Layout", desc: "Runs user draw_ui(ctx). open_control() reads fresh input immediately; configure_box() submits sizing. Two-pass layout computes intrinsic fit widths, flex grow, word wrap, and final bounds." },
      { name: "4. Prepaint & Hit Geom", desc: "Emits Paint_Frame command stream (rects, SDF shapes, text runs, shadows, backdrop_blur) and builds flat clipped hit-test rectangles (with pointer_hit_slop) for the next frame." },
      { name: "5. Dirty Tile Hash", desc: "CPU computes per-tile command hashes (cpu_compute_dirty_rects); Vulkan runs bin_coarse (128px) -> bin_fine (16px) comparing tile_hash_buf so unchanged tiles skip shading completely." },
      { name: "6. Present", desc: "Wayland: blits damage to next free 5-slot DMA-BUF + signals explicit sync timeline (no VkSwapchainKHR!). Windows: DirectComposition visual commit. Android: VK_KHR_android_surface (MAILBOX)." },
    ];
    let activeMode = "LowLatency";
    let activeStage = 0;

    const modeNotes = {
      OnDemand: "<strong>.OnDemand:</strong> Renders only when input arrives, request_frame() is called, or schedule_frame_in() fires. Lowest power for static apps.",
      LowLatency: "<strong>.LowLatency:</strong> Event-driven when idle (0% CPU), PLUS late input sampling & up to 3 in-flight frames during active drags so UI stays glued to hardware cursor.",
      Adaptive: "<strong>.Adaptive:</strong> Paces smoothly to display refresh rate during animations/input and backs off when idle.",
      Vsync: "<strong>.Vsync:</strong> Continuous compositor-synced cadence every vblank.",
      Uncapped: "<strong>.Uncapped:</strong> Continuous render as fast as the GPU/CPU completes (for benchmarking).",
    };

    const $note = el.querySelector("#fp-mode-note");
    const $grid = el.querySelector("#fp-stages");
    const $detail = el.querySelector("#fp-detail");

    function render() {
      $note.innerHTML = modeNotes[activeMode];
      $grid.innerHTML = stages.map((st, i) => `
        <div class="stage-card${i === activeStage ? " active" : ""}" data-st="${i}">
          <div class="stage-num">Stage ${i + 1}</div>
          <div class="stage-name">${esc(st.name.replace(/^\d+\.\s*/, ""))}</div>
        </div>`).join("");
      $detail.textContent = stages[activeStage].desc;
    }

    el.addEventListener("click", (e) => {
      const mb = e.target.closest("[data-fp-mode]");
      if (mb) {
        activeMode = mb.dataset.fpMode;
        el.querySelectorAll("[data-fp-mode]").forEach((b) => b.classList.toggle("active", b === mb));
        render();
        return;
      }
      const sc = e.target.closest("[data-st]");
      if (sc) {
        activeStage = parseInt(sc.dataset.st, 10);
        render();
      }
    });
    render();
  }

  function mountDmabufRing() {
    const el = document.getElementById("widget-dmabuf-ring");
    if (!el) return;
    const slots = [0, 1, 2, 3, 4].map((i) => ({ id: i, state: "free", pt: 0, stale: 0, w: 1536, h: 1024 }));
    let cur = 0;
    let timeline = 0;
    let logicalW = 1440, logicalH = 900;

    const $slots = el.querySelector("#dmabuf-slots");
    const $log = el.querySelector("#dmabuf-log");

    function render(msg) {
      $slots.innerHTML = slots.map((s) => `
        <div class="ring-slot ${s.state}">
          <strong>Slot ${s.id}</strong><br>
          State: <code>${s.state}</code><br>
          Sync pt: <code>${s.pt}</code><br>
          Stale dmg: <code>${s.stale}</code><br>
          Alloc: <code>${s.w}×${s.h}</code>
        </div>`).join("");
      if (msg) $log.textContent = msg;
    }

    el.addEventListener("click", (e) => {
      const act = e.target.closest("[data-ring-act]")?.dataset.ringAct;
      if (!act) return;
      if (act === "submit") {
        // Pick next free slot
        let picked = slots.find((s) => s.state === "free");
        if (!picked) {
          render("All 5 slots busy -> returns .Swapchain_Busy without blocking on vkDeviceWaitIdle!");
          return;
        }
        // Any previously gpu-busy slot moves to compositor
        for (const s of slots) if (s.state === "gpu") s.state = "compositor";
        timeline++;
        picked.state = "gpu";
        picked.pt = timeline;
        picked.stale = 0;
        for (const s of slots) if (s !== picked) s.stale++;
        cur = picked.id;
        render(`Submitted Frame #${timeline} to Slot ${picked.id} (blitted new damage + stale_rects, signaled syncobj pt=${timeline}). Other slots accumulated +1 stale damage rect.`);
      } else if (act === "release") {
        const held = slots.find((s) => s.state === "compositor") || slots.find((s) => s.state === "gpu");
        if (!held) { render("All slots are already free."); return; }
        held.state = "free";
        render(`Compositor signaled release timeline for Slot ${held.id} — returned to free pool with zero stall.`);
      } else if (act === "resize") {
        logicalW = logicalW === 1440 ? 1510 : 1440;
        logicalH = logicalH === 900 ? 960 : 900;
        const needRealloc = logicalW > slots[0].w || logicalH > slots[0].h;
        render(needRealloc
          ? `Resized to ${logicalW}×${logicalH}: exceeds headroom, retiring old DMA-BUF lazily on timeline.`
          : `Resized to ${logicalW}×${logicalH}: fits inside 256px headroom (${slots[0].w}×${slots[0].h}) — ZERO Vulkan image reallocation, ZERO swapchain recreate!`);
      }
    });
    render("Ready. Click 'Submit Frame' or 'Resize Window' to observe Sati's 5-slot zero-swapchain DMA-BUF ring.");
  }

  function mountBoxScopingViz() {
    const el = document.getElementById("widget-box-scoping");
    if (!el) return;
    const modes = {
      box: {
        title: "sati.box(cfg, id) — Lexical @(deferred_in_out)",
        timeline: "1. open_box + configure_box(OLD offset)  →  2. interact() updates offset  →  3. close_box (deferred at scope exit)",
        note: "Best for 95% of UI (containers, cards, toolbars). Automatic closing guarantees balanced stacks. Caveat: if you mutate position/size inside the body after sati.box() already configured it, that change renders on the NEXT frame (1-frame lag during drags).",
      },
      open_box: {
        title: "sati.open_box(cfg, id) + defer sati.close_box() — Manual LIFO",
        timeline: "1. open_box + configure_box  →  2. early-return safe via defer close_box()  →  3. helper procs can split open/close",
        note: "Use when writing reusable begin/end helper functions or early-returning from a procedure without deeply nested if-blocks.",
      },
      open_control: {
        title: "sati.open_control(id, icfg) + sati.configure_box(cfg) — 0-Frame Drag Latency",
        timeline: "1. open_control() reads THIS frame's pointer  →  2. mutate x/y/size NOW  →  3. configure_box(NEW offset)  →  4. close_box()",
        note: "Required for splitters, sliders, movable tabs, and draggable floating overlays (like Keybr's keyboard/text zoomer). Because configure_box() runs AFTER handling pointer input, the element paints at the exact current cursor position on the very same frame (0-frame lag).",
      },
    };
    const $out = el.querySelector("#bs-out");
    function show(k) {
      const m = modes[k];
      $out.innerHTML = `<strong>${esc(m.title)}</strong><div style="font-family:var(--font-mono);font-size:12.5px;margin:8px 0;padding:8px 10px;background:var(--bg-code);border-radius:5px;border:1px solid var(--border)">${esc(m.timeline)}</div><p style="margin:0;font-size:13.5px;color:var(--ink-secondary)">${esc(m.note)}</p>`;
    }
    el.addEventListener("click", (e) => {
      const b = e.target.closest("[data-bs-mode]");
      if (!b) return;
      el.querySelectorAll("[data-bs-mode]").forEach((x) => x.classList.toggle("active", x === b));
      show(b.dataset.bsMode);
    });
    show("open_control");
  }

  // --- Boot ---
  initTheme();
  buildSearchIndex();
  window.addEventListener("hashchange", renderRoute);
  renderRoute();
})();
