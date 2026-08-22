#!/usr/bin/env node
// Validates a generated session.html against the drill page contract.
// Usage: node check-page.mjs <path-to-session.html>
import { existsSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";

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

// The shell is the page minus the session content. Session content is written
// by the agent and is about whatever the user is being drilled on, so it must
// never be scanned by the assertions that describe the page's own machinery --
// a timeline entry about the Fetch API is not a fetch() call.
const SESSION_BLOCK =
  /<script id="session-data" type="application\/json">[\s\S]*?<\/script>/;
const shell = html.replace(SESSION_BLOCK, "");

// --- shell assertions -------------------------------------------------
check(
  shell.includes('<script src="../_assets/mermaid.min.js"></script>'),
  "loads vendored mermaid by relative path"
);
check(!/\bfetch\s*\(/.test(shell), "page makes no fetch() calls (blocked on file://)");
check(
  shell.includes("prefers-color-scheme"),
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

// A literal </script> inside the JSON closes the block early: the browser dumps
// the remainder as body text and the parse below fails with a message that says
// nothing about the real cause. Catch it here and name the fix.
const openTag = '<script id="session-data" type="application/json">';
const afterOpen = html.slice(html.indexOf(openTag) + openTag.length);
const nextOpen = afterOpen.search(/<script\b/i);
const region = nextOpen === -1 ? afterOpen : afterOpen.slice(0, nextOpen);
check(
  (region.match(/<\/script>/gi) || []).length <= 1,
  'no literal "</script>" inside session-data — inside JSON strings write "<\\/script>"'
);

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
const hasReload = shell.includes("DRILL_RELOAD");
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

// --- the vendored mermaid sibling must actually be there --------------
// The <script src> tag above only proves the page asks for the file. A session
// directory copied away from its drill root still passes every other assertion
// while rendering every diagram as raw source.
if (data.sessionId === "SESSION_ID") {
  ok("unseeded template: no drill root to check for ../_assets/mermaid.min.js");
} else {
  const mermaidPath = resolve(dirname(resolve(path)), "../_assets/mermaid.min.js");
  check(
    existsSync(mermaidPath),
    `vendored mermaid exists on disk at ${mermaidPath} (copy the session directory together with its _assets sibling)`
  );
}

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
