#!/usr/bin/env node
// Validates a generated session.html against the drill page contract.
// Usage: node check-page.mjs <path-to-session.html>
import { readFileSync } from "node:fs";

const path = process.argv[2];
if (!path) {
  console.error("usage: check-page.mjs <path-to-session.html>");
  process.exit(2);
}

let fails = 0;
const ok = (m) => console.log(`ok: ${m}`);
const fail = (m) => { console.log(`FAIL: ${m}`); fails++; };
const check = (cond, m) => (cond ? ok(m) : fail(m));

const html = readFileSync(path, "utf8");

// --- shell assertions -------------------------------------------------
check(
  html.includes('<script src="../_assets/mermaid.min.js"></script>'),
  "loads vendored mermaid by relative path"
);
check(!/\bfetch\s*\(/.test(html), "page makes no fetch() calls (blocked on file://)");
check(
  html.includes("prefers-color-scheme"),
  "page defines a dark-mode palette"
);

// --- session data -----------------------------------------------------
const m = html.match(
  /<script id="session-data" type="application\/json">([\s\S]*?)<\/script>/
);
if (!m) {
  fail("no <script id=\"session-data\" type=\"application/json\"> block");
  console.log(`\n${fails} failure(s)`);
  process.exit(1);
}
ok("has a session-data block");

let data;
try {
  data = JSON.parse(m[1]);
  ok("session-data parses as JSON");
} catch (e) {
  fail(`session-data is not valid JSON: ${e.message}`);
  console.log(`\n${fails} failure(s)`);
  process.exit(1);
}

for (const key of ["sessionId", "topic", "date", "status", "timeline", "concepts", "quiz"]) {
  check(key in data, `session-data has "${key}"`);
}
check(
  data.status === "live" || data.status === "final",
  `status is "live" or "final" (got ${JSON.stringify(data.status)})`
);
check(Array.isArray(data.timeline), "timeline is an array");
check(Array.isArray(data.concepts), "concepts is an array");
check(Array.isArray(data.quiz), "quiz is an array");

// --- reload timer is status-dependent ---------------------------------
const hasReload = html.includes("DRILL_RELOAD");
if (data.status === "live") {
  check(hasReload, "live page carries the reload timer");
} else {
  check(!hasReload, "final page has the reload timer stripped");
}

// --- concepts ---------------------------------------------------------
const MERMAID_TYPES = [
  "flowchart", "graph", "sequenceDiagram", "stateDiagram", "stateDiagram-v2",
  "classDiagram", "erDiagram", "journey", "gantt", "pie", "timeline",
];
(data.concepts ?? []).forEach((c, i) => {
  for (const key of ["title", "mechanism", "whyIntuitionFails", "boundary"]) {
    check(
      typeof c[key] === "string" && c[key].trim().length > 0,
      `concept[${i}].${key} is a non-empty string`
    );
  }
  if (c.diagram != null) {
    const firstWord = String(c.diagram).trim().split(/\s|\n/)[0];
    check(
      MERMAID_TYPES.includes(firstWord),
      `concept[${i}].diagram starts with a known mermaid type (got "${firstWord}")`
    );
  }
});

// --- timeline ---------------------------------------------------------
(data.timeline ?? []).forEach((t, i) => {
  for (const key of ["scenario", "committed", "broke", "correction"]) {
    check(
      typeof t[key] === "string" && t[key].trim().length > 0,
      `timeline[${i}].${key} is a non-empty string`
    );
  }
});

// --- quiz -------------------------------------------------------------
(data.quiz ?? []).forEach((q, i) => {
  check(
    typeof q.q === "string" && q.q.trim().length > 0,
    `quiz[${i}].q is a non-empty string`
  );
  const opts = Array.isArray(q.options) ? q.options : [];
  check(opts.length >= 2, `quiz[${i}] has at least 2 options`);
  const correct = opts.filter((o) => o.correct === true);
  check(correct.length === 1, `quiz[${i}] has exactly one correct option (got ${correct.length})`);
  opts.forEach((o, j) => {
    check(
      typeof o.text === "string" && o.text.trim().length > 0,
      `quiz[${i}].options[${j}].text is non-empty`
    );
    check(
      typeof o.why === "string" && o.why.trim().length > 0,
      `quiz[${i}].options[${j}].why is non-empty (every distractor must explain itself)`
    );
  });
});

if (data.status === "final") {
  check((data.quiz ?? []).length >= 6, `final page has at least 6 quiz questions (got ${(data.quiz ?? []).length})`);
  check(
    (data.quiz ?? []).some((q) => q.fromYourSession === true),
    "final page has at least one quiz question drawn from this session's misses"
  );
}

console.log();
if (fails === 0) {
  console.log("PASS (page contract)");
  process.exit(0);
}
console.log(`${fails} failure(s)`);
process.exit(1);
