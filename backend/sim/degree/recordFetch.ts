// A fetch that records Penn's public answers once and then serves them from one
// file, so a simulator run costs no network and gives the same answer twice.
//
// The store is one gzip'd JSON file of {url: {status, body}}. No timestamps are
// kept in it. JSON bodies are slimmed before storing (course descriptions and
// section lists are dropped): neither the planner nor the checker reads them,
// and they are most of the bytes.

import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { gunzipSync, gzipSync } from "node:zlib";

export interface Entry {
  status: number;
  body: string;
}

export interface Recorder {
  fetch: typeof fetch;
  entries: Map<string, Entry>;
  /** URLs asked for in replay mode that the store does not hold. */
  misses: string[];
  save(): void;
}

const DROP = new Set([
  "description", "sections", "syllabus_url", "pre_ngss_requirements", "instructor_quality", "difficulty",
  "work_required", "recommendation_score",
]);

function slim(url: string, body: string): string {
  if (!url.includes("penncoursereview.com")) return body;
  try {
    const one = (v: unknown): unknown => {
      if (!v || typeof v !== "object" || Array.isArray(v)) return v;
      const out: Record<string, unknown> = {};
      for (const [k, x] of Object.entries(v as Record<string, unknown>)) {
        if (DROP.has(k)) continue;
        out[k] = k === "attributes" && Array.isArray(x)
          ? x.map((a) => (a && typeof a === "object" ? { code: (a as { code?: unknown }).code } : a))
          : x;
      }
      return out;
    };
    const j = JSON.parse(body);
    return JSON.stringify(Array.isArray(j) ? j.map(one) : one(j));
  } catch {
    return body;
  }
}

const MAX_CONCURRENT = 4;
const SAVE_EVERY = 200;

export function makeFetch(mode: "record" | "replay", storePath: string): Recorder {
  const entries = new Map<string, Entry>();
  if (existsSync(storePath)) {
    const all = JSON.parse(gunzipSync(readFileSync(storePath)).toString("utf8")) as Record<string, Entry>;
    for (const [k, v] of Object.entries(all)) entries.set(k, v);
  }
  const misses: string[] = [];
  const missSet = new Set<string>();
  let dirty = 0;
  let running = 0;
  const queue: (() => void)[] = [];
  const inflight = new Map<string, Promise<Entry>>();

  const save = () => {
    if (mode !== "record" || dirty === 0) return;
    mkdirSync(dirname(storePath), { recursive: true });
    const sorted: Record<string, Entry> = {};
    for (const k of [...entries.keys()].sort()) sorted[k] = entries.get(k)!;
    writeFileSync(storePath, gzipSync(JSON.stringify(sorted), { level: 9 }));
    dirty = 0;
  };

  const slot = async () => {
    while (running >= MAX_CONCURRENT) await new Promise<void>((r) => queue.push(r));
    running++;
  };
  const release = () => {
    running--;
    queue.shift()?.();
  };

  // The caller's abort signal is deliberately not passed on: a request the
  // planner gave up on is still worth recording for the next pass.
  const download = async (url: string): Promise<Entry> => {
    await slot();
    try {
      let last = "";
      for (let attempt = 0; attempt < 3; attempt++) {
        try {
          const res = await fetch(url, {
            headers: { "User-Agent": "degree-simulator", Accept: "application/json" },
            signal: AbortSignal.timeout(60_000),
          });
          const body = await res.text();
          if (res.status < 500 && res.status !== 429) {
            const e = { status: res.status, body: res.ok ? slim(url, body) : "" };
            entries.set(url, e);
            if (++dirty >= SAVE_EVERY) save();
            return e;
          }
          last = `http ${res.status}`;
        } catch (err) {
          last = String(err);
        }
        await new Promise((r) => setTimeout(r, 1000 * 2 ** attempt));
      }
      throw new Error(`fetch failed (${last}): ${url}`);
    } finally {
      release();
    }
  };

  const fake = (async (input: string | URL | Request) => {
    const url = typeof input === "string" ? input : input instanceof URL ? input.href : input.url;
    let e = entries.get(url);
    if (!e && mode === "record") {
      let p = inflight.get(url);
      if (!p) {
        p = download(url).finally(() => inflight.delete(url));
        inflight.set(url, p);
      }
      e = await p;
    }
    if (!e) {
      if (!missSet.has(url)) {
        missSet.add(url);
        misses.push(url);
      }
      return new Response("", { status: 404 });
    }
    return new Response(e.body, { status: e.status, headers: { "content-type": "application/json" } });
  }) as typeof fetch;

  return { fetch: fake, entries, misses, save };
}
