import { strict as assert } from "node:assert";
import {
  candidatesBlock,
  clearSuggestCache,
  fetchCandidates,
  LOOKUP_FAILED_ANSWER,
  rankCandidates,
  type CandidateRow,
} from "../supabase/functions/_shared/degreeSuggest.ts";
import { buildDegreeAdvice, readDegreeLookup, type DegreeAdvisorBody } from "../supabase/functions/_shared/degreeAdvisor.ts";
import { buildTakenSet } from "../supabase/functions/_shared/degreeTaken.ts";
import { handleDegreeAdvisor } from "../supabase/functions/degree-advisor/index.ts";
import { GRANTED, installStub } from "./support/edgeStub.ts";

const row = (code: string, over: Partial<CandidateRow> = {}): CandidateRow => ({
  code, title: `Title ${code}`, credits: 1, sections: 1, quality: 3, crosslistings: [], ...over,
});

Deno.test("degree-suggest: rankCandidates filters what a student should not be told to take", () => {
  const taken = buildTakenSet(["ASTR 1211", "MATH 2400"]);
  const rows = [
    row("ASTR 1211"), // taken
    row("ASTR 1212", { crosslistings: ["PHYS 1212"] }),
    row("ASTR 5000"), // graduate
    row("ASTR 3997"), // independent study number
    row("ASTR 3100", { title: "Special Topics in Stars" }),
    row("ASTR 3200", { title: "Senior Thesis" }),
    row("ASTR 3300", { credits: 0 }),
    row("ASTR 3400", { sections: 0 }),
    row("MATH 0900"), // below a taken higher MATH course
    row("CHEM 0100"), // no taken CHEM, kept
    row("ASTR 1213", { crosslistings: ["MATH 2400"] }), // crosslist taken
  ];
  const out = rankCandidates(rows, taken.isTaken, taken.codes);
  assert.deepEqual(out.map((c) => c.code), ["ASTR 1212", "CHEM 0100"]);
});

Deno.test("degree-suggest: rankCandidates orders by sections, quality, code and caps at 8", () => {
  const rows = [
    row("AAAA 1000", { sections: 2, quality: 3 }),
    row("BBBB 1000", { sections: 5, quality: 2 }),
    row("CCCC 1000", { sections: 2, quality: 3.5 }),
    row("DDDD 1000", { sections: 2, quality: 3 }),
    ...Array.from({ length: 10 }, (_, i) => row(`ZZZZ 10${String(i).padStart(2, "0")}`, { sections: 1 })),
  ];
  const out = rankCandidates(rows, () => false, []);
  assert.equal(out.length, 8);
  assert.deepEqual(out.slice(0, 4).map((c) => c.code), ["BBBB 1000", "CCCC 1000", "AAAA 1000", "DDDD 1000"]);
  assert.deepEqual(out[0], { code: "BBBB 1000", title: "Title BBBB 1000", credits: 1, sections: 5 });
  assert.deepEqual(rankCandidates([...rows].reverse(), () => false, []), out);
});

Deno.test("degree-suggest: candidatesBlock", () => {
  const text = candidatesBlock([
    { code: "ASTR 1211", title: "Intro Astrophysics I", credits: 1, sections: 1 },
    { code: "GEOL 1100", title: "Earth", credits: 0.5, sections: 3 },
  ]);
  assert.equal(
    text,
    "CANDIDATES (real Penn courses offered soon that the student has not taken; pick from these only):\n" +
      "ASTR 1211 | Intro Astrophysics I | 1 cu | 1 section\nGEOL 1100 | Earth | 0.5 cu | 3 sections",
  );
});

Deno.test("degree-suggest: fetchCandidates merges semesters, never throws", async () => {
  clearSuggestCache();
  const urls: string[] = [];
  const ok = (async (u: string | URL | Request) => {
    urls.push(String(u));
    return new Response(JSON.stringify([
      { id: "ASTR-1211", title: "Intro", credits: 1, num_sections: urls.length, course_quality: 3 },
    ]), { status: 200 });
  }) as typeof fetch;
  const rows = await fetchCandidates({ attributes: ["EUNS"], subjects: [], term: null }, new Date("2026-12-13T12:00:00Z"), { fetchImpl: ok });
  assert.equal(rows.length, 1);
  assert.equal(rows[0].code, "ASTR 1211");
  assert.ok(urls.every((u) => u.includes("search/courses/?attributes=EUNS")));
  assert.equal(urls.length, 2);
  clearSuggestCache();
  const boom = (async () => { throw new Error("down"); }) as typeof fetch;
  assert.deepEqual(await fetchCandidates({ attributes: ["EUNS"], subjects: ["MATH"], term: null }, new Date(), { fetchImpl: boom }), []);
  const hang = ((_u: unknown, init?: RequestInit) =>
    new Promise<Response>((_r, rej) => init?.signal?.addEventListener("abort", () => rej(new Error("abort"))))) as typeof fetch;
  const t0 = Date.now();
  assert.deepEqual(await fetchCandidates({ attributes: ["EUNS"], subjects: [], term: null }, new Date(), { fetchImpl: hang, wallMs: 150 }), []);
  assert.ok(Date.now() - t0 < 2000);
});

Deno.test("degree-suggest: lookup is read leniently and the term must be listed", () => {
  const body = { terms: [{ code: "202730", label: "Fall 2027" }] } as DegreeAdvisorBody;
  const t = (l: unknown) => JSON.stringify({ lookup: l });
  assert.equal(readDegreeLookup(t(null), body), null);
  assert.equal(readDegreeLookup("nope", body), null);
  assert.equal(readDegreeLookup(t({ attributes: [], subjects: [], term: null }), body), null);
  assert.deepEqual(readDegreeLookup(t({ attributes: ["euns", "bad code", "EUMA"], subjects: ["math"], term: "202730" }), body),
    { attributes: ["EUNS", "EUMA"], subjects: ["MATH"], term: "202730" });
  assert.equal(readDegreeLookup(t({ attributes: ["EUNS"], subjects: [], term: "209930" }), body)!.term, null);
});

Deno.test("degree-suggest: a looked-up code may be added without a tag, but not if taken", () => {
  const body = {
    question: "q", history: [], context: "c", terms: [{ code: "202730", label: "Fall 2027" }], addable: [],
    programs: [], requirements: [], now: "2026-12-13T12:00:00Z", round: 1,
  } as unknown as DegreeAdvisorBody;
  const text = JSON.stringify({
    actions: [
      { op: "add", code: "ASTR 1211", term: "202730", toTerm: null, for: null },
      { op: "add", code: "ASTR 1212", term: "202730", toTerm: null, for: null },
    ],
    whatIf: null, lookup: null, planning: false, answer: "ok",
  });
  const taken = buildTakenSet(["ASTR 1212"]);
  const withLooked = buildDegreeAdvice(text, body, taken, new Set(["ASTR 1211", "ASTR 1212"]));
  assert.deepEqual(withLooked.actions.map((a) => a.code), ["ASTR 1211"]);
  assert.deepEqual(withLooked.pickCodes, []);
  assert.equal(buildDegreeAdvice(text, body, taken).actions.length, 0);
});

// ---- handler -----------------------------------------------------------

const body = (over: Record<string, unknown> = {}) => ({
  question: "Recommend a class for my math and natural science elective",
  history: [], context: "audit text", terms: [{ code: "202730", label: "Fall 2027" }],
  addable: ["CIS 4710"], now: "2026-12-13T12:00:00Z", ...over,
});
const post = (b: unknown) =>
  handleDegreeAdvisor(new Request("http://functions.test/degree-advisor", {
    method: "POST",
    headers: { Authorization: "Bearer test-jwt", "content-type": "application/json" },
    body: JSON.stringify(b),
  }));

function lookupStub(replies: unknown[], penn: "rows" | "fail") {
  clearSuggestCache();
  const stub = installStub({ reserve: () => GRANTED, openrouter: { kind: "json", content: "{}" } });
  const base = globalThis.fetch;
  const sent: Array<{ messages: Array<{ role: string; content: string }> }> = [];
  let pennCalls = 0;
  globalThis.fetch = (async (input: Request | URL | string, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith("https://openrouter.ai/")) {
      const b = JSON.parse(String(init?.body ?? "{}"));
      sent.push({ messages: b.messages });
      const reply = replies[Math.min(sent.length - 1, replies.length - 1)];
      return new Response(JSON.stringify({ choices: [{ message: { content: JSON.stringify(reply) } }] }), {
        status: 200, headers: { "content-type": "application/json" },
      });
    }
    if (url.startsWith("https://penncoursereview.com/")) {
      pennCalls++;
      if (penn === "fail") return new Response("no", { status: 500 });
      return new Response(JSON.stringify([
        { id: "ASTR-1211", title: "Intro Astrophysics I", credits: 1, num_sections: 3, course_quality: 3.2 },
        { id: "GEOL-1100", title: "Earth", credits: 1, num_sections: 2, course_quality: 3 },
      ]), { status: 200 });
    }
    return base(input as any, init);
  }) as typeof fetch;
  return { sent, pennCalls: () => pennCalls, restore: () => { globalThis.fetch = base; stub.restore(); } };
}

const first = { actions: [], whatIf: null, lookup: { attributes: ["EUNS"], subjects: [], term: null }, planning: false, answer: "Checking Penn's course list." };

Deno.test("degree-suggest: lookup makes a second model call carrying CANDIDATES and returns its answer", async () => {
  const s = lookupStub([first, {
    actions: [], whatIf: null, lookup: null, planning: false,
    answer: "ASTR 1211 Intro Astrophysics I or GEOL 1100 Earth would count toward it.",
  }], "rows");
  try {
    const res = await post(body());
    assert.equal(res.status, 200);
    const out = await res.json();
    assert.equal(s.sent.length, 2);
    assert.ok(!s.sent[0].messages.some((m) => m.content.includes("CANDIDATES (real")));
    const last = s.sent[1].messages.at(-1)!;
    assert.ok(last.content.includes("CANDIDATES (real Penn courses"));
    assert.ok(last.content.includes("ASTR 1211 | Intro Astrophysics I | 1 cu | 3 sections"));
    assert.ok(out.answer.includes("ASTR 1211"));
    assert.deepEqual(Object.keys(out).sort(), ["actions", "answer", "dropped", "model", "planning", "whatIf"]);
  } finally {
    s.restore();
  }
});

Deno.test("degree-suggest: a failed catalogue answers honestly with no second model call", async () => {
  const s = lookupStub([first], "fail");
  try {
    const out = await (await post(body())).json();
    assert.equal(out.answer, LOOKUP_FAILED_ANSWER);
    assert.deepEqual(out.actions, []);
    assert.equal(s.sent.length, 1);
    assert.ok(s.pennCalls() > 0);
  } finally {
    s.restore();
  }
});

Deno.test("degree-suggest: lookup null is the single call as before", async () => {
  const s = lookupStub([{ ...first, lookup: null, answer: "Plain answer." }], "rows");
  try {
    const out = await (await post(body())).json();
    assert.equal(out.answer, "Plain answer.");
    assert.equal(s.sent.length, 1);
    assert.equal(s.pennCalls(), 0);
  } finally {
    s.restore();
  }
});

Deno.test("degree-suggest: a candidate may be added and carries its title and credits", async () => {
  const s = lookupStub([first, {
    actions: [{ op: "add", code: "ASTR 1211", term: "202730", toTerm: null, for: null }],
    whatIf: null, lookup: null, planning: false, answer: "Added ASTR 1211; it would count toward it.",
  }], "rows");
  try {
    const out = await (await post(body())).json();
    assert.equal(out.actions.length, 1);
    assert.equal(out.actions[0].code, "ASTR 1211");
    assert.equal(out.actions[0].title, "Intro Astrophysics I");
    assert.equal(out.actions[0].credits, 1);
  } finally {
    s.restore();
  }
});
