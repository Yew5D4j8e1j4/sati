#!/usr/bin/env node
// Exports sati/docs/{guide,verbose,api}/*.js into structured JSON (docs_data.json)
// embedded by the native Sati documentation viewer (examples/docs).

import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const docsRoot = path.resolve(__dirname, "../../docs");
const outPath = path.resolve(__dirname, "docs_data.json");

function decodeEntities(s) {
  return String(s ?? "")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&mdash;/g, "—")
    .replace(/&ndash;/g, "–")
    .replace(/&rarr;/g, "→")
    .replace(/&larr;/g, "←")
    .replace(/&nbsp;/g, " ");
}

function cleanCode(s) {
  return String(s ?? "")
    .replace(/\r\n/g, "\n")
    .replace(/\t/g, "    ")
    .trimEnd();
}

function stripTags(html) {
  return decodeEntities(
    String(html ?? "")
      .replace(/<br\s*\/?>/gi, "\n")
      .replace(/<[^>]+>/g, "")
      .replace(/[ \t]+\n/g, "\n")
      .replace(/\n[ \t]+/g, "\n")
      .replace(/[ \t]{2,}/g, " ")
      .trim()
  );
}

// Parse inline HTML (<strong>, <em>, <code>) into plain text + UTF-8 byte-offset spans.
function parseInline(html) {
  const src = String(html ?? "")
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/\s+/g, " ")
    .trim();

  let out = "";
  const spans = [];
  const stack = [];
  let i = 0;

  while (i < src.length) {
    if (src[i] === "<") {
      const gt = src.indexOf(">", i);
      if (gt === -1) break;
      const tag = src.slice(i + 1, gt).trim().toLowerCase();
      if (tag === "strong" || tag === "b") {
        stack.push({ kind: "bold", start: Buffer.byteLength(out, "utf8") });
      } else if (tag === "/strong" || tag === "/b") {
        for (let k = stack.length - 1; k >= 0; k--) {
          if (stack[k].kind === "bold") {
            const st = stack.splice(k, 1)[0];
            const end = Buffer.byteLength(out, "utf8");
            if (end > st.start) spans.push({ start: st.start, end, kind: "bold" });
            break;
          }
        }
      } else if (tag === "em" || tag === "i") {
        stack.push({ kind: "italic", start: Buffer.byteLength(out, "utf8") });
      } else if (tag === "/em" || tag === "/i") {
        for (let k = stack.length - 1; k >= 0; k--) {
          if (stack[k].kind === "italic") {
            const st = stack.splice(k, 1)[0];
            const end = Buffer.byteLength(out, "utf8");
            if (end > st.start) spans.push({ start: st.start, end, kind: "italic" });
            break;
          }
        }
      } else if (tag === "code") {
        stack.push({ kind: "code", start: Buffer.byteLength(out, "utf8") });
      } else if (tag === "/code") {
        for (let k = stack.length - 1; k >= 0; k--) {
          if (stack[k].kind === "code") {
            const st = stack.splice(k, 1)[0];
            const end = Buffer.byteLength(out, "utf8");
            if (end > st.start) spans.push({ start: st.start, end, kind: "code" });
            break;
          }
        }
      }
      i = gt + 1;
      continue;
    }
    const nextLt = src.indexOf("<", i);
    const chunk = nextLt === -1 ? src.slice(i) : src.slice(i, nextLt);
    out += decodeEntities(chunk);
    i = nextLt === -1 ? src.length : nextLt;
  }

  return { text: out.trim(), spans };
}

// Execute docs JS modules in a clean sandbox
const sandbox = {
  window: {
    SATI_DOCS: { guide: [], verbose: [], apiCategories: [] },
  },
};
vm.createContext(sandbox);

const loadScript = (rel) => {
  const full = path.join(docsRoot, rel);
  const src = fs.readFileSync(full, "utf8");
  vm.runInContext(src, sandbox, { filename: full });
};

loadScript("guide/guide.js");
loadScript("verbose/core_and_layout.js");
loadScript("verbose/text_and_renderers.js");
loadScript("verbose/platforms_and_kits.js");
for (const f of [
  "api/api_core.js",
  "api/api_input_paint.js",
  "api/api_text_media.js",
  "api/api_widgets.js",
  "api/api_widgets_kde.js",
  "api/api_platforms.js",
  "api/api_renderers.js",
]) {
  loadScript(f);
}

function extractBlocks(renderFn) {
  const sentinels = [];
  const R = {
    renderCodeBlock(code, lang = "odin", title = "") {
      const idx = sentinels.length;
      sentinels.push({
        kind: "code",
        title: String(title || lang),
        lang: String(lang || "odin"),
        code: cleanCode(code),
      });
      return `\n<sati-sentinel id="${idx}"></sati-sentinel>\n`;
    },
    renderCaseTabs(cases) {
      const idx = sentinels.length;
      sentinels.push({
        kind: "case_tabs",
        cases: (cases || []).map((c) => ({
          label: String(c.label || ""),
          note: stripTags(c.note || ""),
          lang: String(c.lang || "odin"),
          code: cleanCode(c.code),
        })),
      });
      return `\n<sati-sentinel id="${idx}"></sati-sentinel>\n`;
    },
  };

  const html = renderFn(R);
  const blocks = [];
  let pos = 0;
  const n = html.length;

  function findClosingDiv(startIdx) {
    let depth = 0;
    let i = startIdx;
    while (i < n) {
      const nextOpen = html.indexOf("<div", i);
      const nextClose = html.indexOf("</div", i);
      if (nextClose === -1) return n;
      if (nextOpen !== -1 && nextOpen < nextClose) {
        depth++;
        i = nextOpen + 4;
      } else {
        depth--;
        const endTag = html.indexOf(">", nextClose);
        i = endTag === -1 ? n : endTag + 1;
        if (depth <= 0) return i;
      }
    }
    return n;
  }

  while (pos < n) {
    const lt = html.indexOf("<", pos);
    if (lt === -1) break;
    const sub = html.slice(lt);

    if (sub.startsWith("<sati-sentinel ")) {
      const m = sub.match(/^<sati-sentinel id="(\d+)"><\/sati-sentinel>/);
      if (m) {
        blocks.push(sentinels[Number(m[1])]);
        pos = lt + m[0].length;
        continue;
      }
    }

    if (sub.startsWith("<div ")) {
      const end = findClosingDiv(lt);
      const chunk = html.slice(lt, end);
      const wMatch = chunk.match(/^<div class="widget-box" id="([^"]+)">/);
      if (wMatch) {
        const titleM = chunk.match(/<div class="widget-title">([\s\S]*?)<\/div>/);
        const subM = chunk.match(/<div class="widget-sub">([\s\S]*?)<\/div>/);
        blocks.push({
          kind: "widget",
          widget_id: wMatch[1],
          title: stripTags(titleM ? titleM[1] : wMatch[1]),
          text: stripTags(subM ? subM[1] : ""),
        });
        pos = end;
        continue;
      }
      const cMatch = chunk.match(/^<div class="callout(?:\s+([a-z]+))?">/);
      if (cMatch) {
        const titleM = chunk.match(/<div class="callout-title">([\s\S]*?)<\/div>/);
        const bodyHtml = chunk
          .replace(/^<div class="callout[^"]*">/, "")
          .replace(/<\/div>\s*$/, "")
          .replace(/<div class="callout-title">[\s\S]*?<\/div>/, "");
        const parsed = parseInline(bodyHtml);
        blocks.push({
          kind: "callout",
          variant: cMatch[1] || "info",
          title: stripTags(titleM ? titleM[1] : "Note"),
          text: parsed.text,
          spans: parsed.spans,
        });
        pos = end;
        continue;
      }
      pos = end;
      continue;
    }

    const tagMatch = sub.match(/^<(h2|h3|p|ul|ol|table)\b[^>]*>/i);
    if (tagMatch) {
      const tag = tagMatch[1].toLowerCase();
      const closeTag = `</${tag}>`;
      const endIdx = html.toLowerCase().indexOf(closeTag, lt + tagMatch[0].length);
      const inner = endIdx === -1 ? html.slice(lt + tagMatch[0].length) : html.slice(lt + tagMatch[0].length, endIdx);
      pos = endIdx === -1 ? n : endIdx + closeTag.length;

      if (tag === "h2" || tag === "h3") {
        blocks.push({ kind: tag, text: stripTags(inner) });
      } else if (tag === "p") {
        const parsed = parseInline(inner);
        if (parsed.text) blocks.push({ kind: "p", text: parsed.text, spans: parsed.spans });
      } else if (tag === "ul" || tag === "ol") {
        const items = [];
        const liRe = /<li[^>]*>([\s\S]*?)<\/li>/gi;
        let m;
        while ((m = liRe.exec(inner)) !== null) {
          const parsed = parseInline(m[1]);
          if (parsed.text) items.push(parsed.text);
        }
        if (items.length > 0) {
          blocks.push({ kind: tag, items });
        }
      } else if (tag === "table") {
        const headers = [];
        const rows = [];
        const trRe = /<tr[^>]*>([\s\S]*?)<\/tr>/gi;
        let tm;
        while ((tm = trRe.exec(inner)) !== null) {
          const thRe = /<th[^>]*>([\s\S]*?)<\/th>/gi;
          const tdRe = /<td[^>]*>([\s\S]*?)<\/td>/gi;
          const ths = [];
          const tds = [];
          let m;
          while ((m = thRe.exec(tm[1])) !== null) ths.push(stripTags(m[1]));
          while ((m = tdRe.exec(tm[1])) !== null) tds.push(stripTags(m[1]));
          if (ths.length > 0 && headers.length === 0) headers.push(...ths);
          else if (tds.length > 0) rows.push(tds);
        }
        blocks.push({ kind: "table", headers, rows });
      }
      continue;
    }

    pos = lt + 1;
  }

  return blocks;
}

const D = sandbox.window.SATI_DOCS;
const exported = {
  guide: D.guide.map((g) => ({
    id: g.id,
    title: g.title,
    summary: g.summary,
    keywords: g.keywords || "",
    blocks: extractBlocks(g.render),
  })),
  verbose: D.verbose.map((v) => ({
    num: v.num,
    id: v.id,
    group: v.group,
    short_title: v.shortTitle || v.title,
    title: v.title,
    files: v.files || [],
    summary: v.summary,
    keywords: v.keywords || "",
    blocks: extractBlocks(v.render),
  })),
  api_categories: D.apiCategories.map((c) => ({
    id: c.id,
    group: c.group,
    title: c.title,
    verbose_id: c.verboseId || "",
    summary: c.summary || "",
    items: (c.items || []).map((it) => ({
      name: it.name || "",
      kind: it.kind || "",
      file: it.file || "",
      line: it.line || 0,
      platform: it.platform || "All",
      is_private: Boolean(it.private),
      sig: cleanCode(it.sig),
      doc: it.doc || "",
      example: cleanCode(it.example),
      cases: (it.cases || []).map((cs) => ({
        label: cs.label || "",
        note: stripTags(cs.note || ""),
        lang: cs.lang || "odin",
        code: cleanCode(cs.code),
      })),
    })),
  })),
};

fs.writeFileSync(outPath, JSON.stringify(exported));
const totalSymbols = exported.api_categories.reduce((acc, c) => acc + c.items.length, 0);
console.log(
  `Exported ${exported.guide.length} guide, ${exported.verbose.length} verbose, ${exported.api_categories.length} API (${totalSymbols} symbols) -> ${outPath} (${(fs.statSync(outPath).size / 1024).toFixed(1)} KB)`
);
