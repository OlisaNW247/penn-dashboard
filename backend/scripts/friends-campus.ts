// "A simulated campus": a few hundred invented students drive the real
// `penn-verify` and `friends` handlers, over an in-memory store, the way their
// phones would, and two things are measured. First, whether any rule of the
// feature ever breaks (checked against an oracle built from the invented world,
// never from what the server says). Second, how the feature feels as a campus
// adopts it: who sees anyone, how long a new friend takes to appear, what the
// name check costs.
//
//   bash scripts/friends-campus.sh [--seed 1] [--students 300] [--out report.json]
//
// Nothing here reaches a network. Every name, email and number is invented.
//
// One round is one day of the adoption schedule:
//   T+0    everyone already on Smooth opens the app (the periodic upload)
//   T+10m  that round's newcomers set up (verify, name, number, switch on)
//   T+20m, T+35m   open 1 and open 2, the "nudge" window
//   T+100m, T+115m open 3 and open 4, past the hourly upload spacing
//   then some students switch off, hide a class, block, report, leave, and tap
// Checks run after open 2 (with one documented excuse), after open 4 (no
// excuse) and again after the behaviour.
import { handlePennVerify, type PennVerifyDeps } from "../supabase/functions/penn-verify/index.ts";
import { type FriendsDeps, handleFriends } from "../supabase/functions/friends/index.ts";
import { MemoryFriendsStore } from "../supabase/functions/_shared/friendsStoreMemory.ts";
import { BOX_PEPPER, installLocalOnlyFetch, reply, userIdFor } from "./friends-box-core.ts";

// --- randomness ---------------------------------------------------------------

/** mulberry32. A fresh stream per (purpose, student, round) keeps every choice
 *  independent of how many draws came before it, so the three variants of one
 *  seed behave identically wherever the server lets them. */
function stream(...parts: Array<string | number>): () => number {
  let h = 2166136261;
  for (const c of parts.join("|")) h = Math.imul(h ^ c.charCodeAt(0), 16777619);
  let a = h >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const int = (r: () => number, lo: number, hi: number) => lo + Math.floor(r() * (hi - lo + 1));
const pick = <T>(r: () => number, list: T[]) => list[Math.floor(r() * list.length)];
function shuffled<T>(r: () => number, list: T[]): T[] {
  const out = [...list];
  for (let i = out.length - 1; i > 0; i--) {
    const j = Math.floor(r() * (i + 1));
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}

async function sha256Hex(text: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return Array.from(digest, (b) => b.toString(16).padStart(2, "0")).join("");
}

// --- the invented world ---------------------------------------------------------

const FIRSTS = [
  "Maxwell", "Samantha", "Alexandra", "Theodore", "Nicholas", "Isabella", "Benjamin", "Christina", "Daniela", "Gabriel",
  "Priya", "Noor", "Maya", "Jordan", "Wei", "Amara", "Diego", "Hana", "Kwame", "Lucia", "Omar", "Ingrid", "Ravi", "Sofia",
  "Tobias", "Yuki", "Zainab", "Elena", "Felix", "Anika", "Marcus", "Leila", "Dmitri", "Chiara", "Kofi", "Mei",
];
const LASTS = [
  "Arbor", "Bellweather", "Castellan", "Dunmore", "Ellery", "Fairbanks", "Garrison", "Holloway", "Ibarra", "Juniper",
  "Kestrel", "Larkspur", "Merriweather", "Northgate", "Okonedo", "Pemberton", "Quillfeather", "Rosewood", "Sandoval", "Thackery",
];
/** Saved names that have nothing to do with the person, so the name check
 *  must say no. None is a prefix of any first name above. */
const UNRELATED = ["Roomie", "Bestie", "Lab Partner", "Tutor Guy", "Gym Buddy", "Neighbour", "Studio Friend"];
const TAGS = ["econ", "cis", "hall", "club"];
const SUBJECTS = ["CIS", "ECON", "MATH", "PHYS", "CHEM", "ENGL", "HIST", "PSYC", "BIOL", "STAT", "MGMT", "PHIL"];
const PAST_TERMS = ["fall 2025", "spring 2026", "spring 2025", "fall 2024"];
const DEPTS = ["seas", "sas", "wharton"];

/** "impostor" is a number that the card's owner knows as somebody else's: the
 *  student who registered it is not the person on the card. */
type NameStyle = "exact" | "short" | "tagged" | "unrelated" | "impostor";

/** What a victim has saved the number under. No first name above matches. */
const SOMEONE_ELSE = ["Grandma", "Dentist", "Landlord", "Coach Pat"];

interface Card {
  number: string;
  given: string;
  family: string;
  /** Set for a card that is another student's; absent for everyone else. */
  student?: number;
  style?: NameStyle;
}

interface Past {
  code: string;
  term: string;
  section?: string;
}

interface Student {
  i: number;
  name: string;
  first: string;
  last: string;
  email: string;
  number: string;
  hash: string;
  id: string;
  cards: Card[];
  cardHashes: string[];
  byStudent: Map<number, Card>;
  current: string[];
  sections: string[];
  past: Past[];
  /** A Canvas site that is no class and has no course code. */
  club: boolean;
  /** A cohort site, "TAP 2028". Its name reads as a course code, and
   *  PROTOCOL.md (limitations) says the server therefore shows it. */
  program: boolean;
}

interface World {
  students: Student[];
  codes: string[];
  sectionValues: Set<string>;
  order: number[];
}

async function makeWorld(seed: number, n: number): Promise<World> {
  const r = stream(seed, "world");
  const codes: string[] = [];
  while (codes.length < 60) {
    const code = `${pick(r, SUBJECTS)} ${int(r, 1, 9)}${int(r, 0, 9)}${int(r, 0, 9)}0`;
    if (!codes.includes(code)) codes.push(code);
  }
  // Zipf-ish popularity: a few lecture halls, a long tail of seminars.
  const weights = codes.map((_, k) => 1 / Math.pow(k + 2, 0.9));
  const total = weights.reduce((a, b) => a + b, 0);
  const popular = () => {
    let x = r() * total;
    for (let k = 0; k < codes.length; k++) if ((x -= weights[k]) <= 0) return codes[k];
    return codes[codes.length - 1];
  };

  const students: Student[] = [];
  for (let i = 0; i < n; i++) {
    const first = pick(r, FIRSTS);
    const last = pick(r, LASTS);
    const number = `+1215555${String(i).padStart(4, "0")}`;
    students.push({
      i,
      name: `s${i}`,
      first,
      last,
      email: `${first}.${last}${i}@${pick(r, DEPTS)}.upenn.edu`.toLowerCase(),
      number,
      hash: await sha256Hex(number),
      id: await userIdFor(`s${i}`),
      cards: [],
      cardHashes: [],
      byStudent: new Map(),
      current: [],
      sections: [],
      past: [],
      club: r() < 0.15,
      program: r() < 0.15,
    });
  }

  // Friend groups. About one student in twenty belongs to none.
  const loners = new Set(students.filter(() => r() < 0.05).map((s) => s.i));
  const social = students.filter((s) => !loners.has(s.i)).map((s) => s.i);
  const groups: number[][] = [];
  for (let pass = 0; pass < 2; pass++) {
    const pool = shuffled(r, social).filter(() => pass === 0 || r() < 0.6);
    while (pool.length >= 3) groups.push(pool.splice(0, int(r, 3, 12)));
  }
  const style = (): NameStyle => {
    const x = r();
    return x < 0.78 ? "exact" : x < 0.85 ? "short" : x < 0.92 ? "tagged" : "unrelated";
  };
  const addCard = (owner: Student, other: Student) => {
    if (owner.i === other.i || owner.byStudent.has(other.i)) return;
    let s = style();
    // A short form needs a shorter prefix of at least three letters.
    if (s === "short" && other.first.length <= 3) s = "exact";
    const card: Card = {
      number: other.number,
      given: s === "exact"
        ? other.first
        : s === "short"
        ? other.first.slice(0, 3)
        : s === "tagged"
        ? `${pick(r, TAGS)} ${other.first}`
        : pick(r, UNRELATED),
      family: s === "exact" && r() < 0.5 ? other.last : "",
      student: other.i,
      style: s,
    };
    owner.byStudent.set(other.i, card);
    owner.cards.push(card);
  };
  for (const group of groups) {
    for (let a = 0; a < group.length; a++) {
      for (let b = a + 1; b < group.length; b++) {
        const x = students[group[a]], y = students[group[b]];
        const roll = r();
        if (roll < 0.62) {
          addCard(x, y);
          addCard(y, x);
        } else if (roll < 0.72) {
          if (r() < 0.5) addCard(x, y);
          else addCard(y, x);
        }
      }
    }
  }

  // Everyone's address book is mostly people who are not students. A few hold
  // more than one upload's worth, which exercises batching.
  for (const s of students) {
    const extra = r() < 0.02 ? int(r, 1000, 1800) : int(r, 40, 260);
    const used = new Set<string>();
    while (used.size < extra) {
      const number = `+1${r() < 0.5 ? "267" : "484"}555${String(int(r, 0, 9999)).padStart(4, "0")}`;
      if (used.has(number)) continue;
      used.add(number);
      s.cards.push({ number, given: pick(r, FIRSTS), family: "" });
    }
    s.cards = shuffled(r, s.cards);
    for (const card of s.cards) s.cardHashes.push(await sha256Hex(card.number));
  }

  // Classes: each group leans toward a couple of courses, so friends overlap.
  const lean = groups.map(() => [popular(), popular()]);
  const sectionValues = new Set<string>();
  const section = () => {
    const v = `${int(r, 4, 7)}0${int(r, 1, 3)}`;
    sectionValues.add(v);
    return v;
  };
  for (const s of students) {
    const wanted = int(r, 4, 5);
    const mine = new Set<string>();
    groups.forEach((g, k) => {
      if (g.includes(s.i)) for (const c of lean[k]) if (mine.size < wanted && r() < 0.5) mine.add(c);
    });
    while (mine.size < wanted) mine.add(popular());
    s.current = [...mine];
    s.sections = s.current.map(section);
    const past = new Map<string, Past>();
    for (let k = int(r, 0, 8); k > 0; k--) {
      const code = popular();
      const term = pick(r, PAST_TERMS);
      past.set(`${code}|${term}`, r() < 0.6 ? { code, term, section: section() } : { code, term });
    }
    s.past = [...past.values()];
  }

  // A few impersonators: students in nobody's group who registered a number
  // that somebody else knows as a third person's. Each has the victim saved
  // properly and the victim has "Grandma" at that number, so the oracle
  // expects no friendship and the question must be answered no. Its own
  // stream, so the rest of the world is the one it was without them.
  const t = stream(seed, "impostors");
  for (const x of shuffled(t, [...loners]).slice(0, Math.max(1, Math.round(n / 60)))) {
    const impostor = students[x];
    const victim = students[pick(t, social)];
    if (victim.byStudent.has(x) || impostor.byStudent.has(victim.i)) continue;
    const known: Card = { number: impostor.number, given: pick(t, SOMEONE_ELSE), family: "", student: x, style: "impostor" };
    const own: Card = { number: victim.number, given: victim.first, family: "", student: victim.i, style: "exact" };
    for (const [owner, card] of [[victim, known], [impostor, own]] as const) {
      owner.byStudent.set(card.student!, card);
      owner.cards.push(card);
      owner.cardHashes.push(await sha256Hex(card.number));
    }
  }

  // Who joins when: friends of people already on are far likelier to come.
  const order: number[] = [];
  const weight = students.map(() => 1);
  const left = new Set(students.map((s) => s.i));
  while (left.size) {
    let sum = 0;
    for (const i of left) sum += weight[i];
    let x = r() * sum;
    let chosen = -1;
    for (const i of left) {
      chosen = i;
      if ((x -= weight[i]) <= 0) break;
    }
    left.delete(chosen);
    order.push(chosen);
    for (const c of students[chosen].cards) if (c.student !== undefined) weight[c.student] += 4;
  }
  return { students, codes, sectionValues, order };
}

// --- the phone's rules, as the Swift app has them ----------------------------

const FULL_SPACING = 3_600_000;
const FAST_SPACING = 900_000;
const FAST_WINDOW = 3 * 86_400_000;
const BATCH = 1_000;

/** `FriendNameCheck.matches` (LowHangingFruitKit/Friends/FriendNameCheck.swift). */
function nameMatches(given: string, family: string, verifiedFirst: string): boolean {
  const words = (t: string) =>
    t.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().replace(/['’]/g, "").split(/[^\p{L}\p{N}]+/u).filter(Boolean);
  const verified = words(verifiedFirst)[0];
  if (!verified) return false;
  const g = words(given);
  const all = [...g, ...words(family)];
  if (all.length === 0) return false;
  const first = g[0] ?? all[0];
  if (first === verified) return true;
  const [short, long] = first.length <= verified.length ? [first, verified] : [verified, first];
  if (short.length >= 3 && long.startsWith(short)) return true;
  return all.includes(verified);
}

interface Phone {
  joined: boolean;
  visible: boolean;
  lastPass: number | null;
  lastFull: number | null;
  fastUntil: number | null;
  spent: boolean;
  pastSent: boolean;
  uploads: number;
  /** Candidates waiting on "is this them?", by id, with the pass that asked. */
  questions: Map<string, number>;
  passes: number;
}
const freshPhone = (uploads = 0): Phone => ({
  joined: false,
  visible: false,
  lastPass: null,
  lastFull: null,
  fastUntil: null,
  spent: false,
  pastSent: false,
  uploads,
  questions: new Map(),
  passes: 0,
});

// --- shapes ----------------------------------------------------------------------

interface Person {
  id: string;
  firstName: string;
  lastName: string;
  hash?: string;
}
interface ListAnswer {
  candidates: Person[];
  friends: Array<Person & { shared: Array<{ code: string }>; boop: string }>;
  boops: Array<{ from: string }>;
  locked?: Record<string, number>;
  nudge?: boolean;
}

export interface Violation {
  round: number;
  rule: string;
  students: number[];
  detail: string;
}

export interface Variant {
  /** The phone acts on `nudge`. */
  nudge: boolean;
  /** The phone stops acting on a nudge an upload could not answer. */
  spentRule: boolean;
}

interface RoundMetrics {
  round: number;
  adoption: number;
  joined: number;
  visible: number;
  seeingAnyShare: number;
  friendsMedian: number;
  friendsBuckets: Record<string, number>;
  cardsWithFriendShare: number;
  lockedCardShare: number;
  mutualOnSmoothShare: number;
  mutualSeenShare: number;
}

export interface Metrics {
  rounds: RoundMetrics[];
  opensUntilSeen: {
    newAndEarlier: Record<string, number>;
    bothNew: Record<string, number>;
  };
  nameCheck: {
    candidatesDecided: number;
    rejected: number;
    asked: number;
    answeredYes: number;
    impostorsRejected: number;
    mutualPairsOnSmooth: number;
    stuckPairs: number;
    stuckShare: number;
  };
  oneSided: { directedContacts: number; studentsWithOne: number; unanswerableNudge: number; theirUploads: number };
  uploads: { total: number; largestHashes: number; largestBytes: number };
  requests: Record<string, number>;
  enumerationSamples: number;
  taps: { sent: number; waiting: number; capped: number };
  behaviour: { switchedOff: number; hidAClass: number; blocks: number; reports: number; suspended: number; left: number; rejoined: number };
}

export interface RunResult {
  violations: Violation[];
  metrics: Metrics;
}

const SCHEDULE = [0.05, 0.1, 0.2, 0.35, 0.5, 0.75, 1, 1];
const MIN = 60_000;
const START = Date.parse("2026-10-05T13:00:00Z");
const pairKey = (a: number, b: number) => a < b ? `${a}:${b}` : `${b}:${a}`;

// --- one run ----------------------------------------------------------------------

async function simulate(world: World, seed: number, variant: Variant, probeEvery: boolean): Promise<RunResult> {
  const { students } = world;
  const n = students.length;
  let now = START;
  // The server's clock moves a millisecond per request, as real requests never
  // share an instant and "matched since your last upload" is about order. The
  // phones keep `now`, so their spacing rules see the schedule exactly.
  let ticks = 0;
  const serverNow = () => now + ticks;
  let round = 0;
  const clock = () => serverNow();
  let store = new MemoryFriendsStore(clock);
  const mail = new Map<string, string>();
  const version = { fetchFn: (() => Promise.resolve(reply(200, {}))) as typeof fetch };
  const env = (k: string) => (k === "LHF_FRIENDS_PEPPER" ? BOX_PEPPER : undefined);
  const professorFetch = ((input: string | URL | Request) => {
    const m = /\/(\d{4}[ABC])\/courses\/([A-Z0-9-]+)\/$/.exec(new URL(new Request(input).url).pathname);
    if (!m) return Promise.resolve(reply(404, {}));
    const sections = [401, 501, 601, 701].map((s, k) => ({
      id: `${m[2]}-${s}`,
      activity: "LEC",
      instructors: [{ id: 100 + (k % 2), name: `Pat Example ${k % 2}` }],
    }));
    return Promise.resolve(reply(200, { sections }));
  }) as typeof fetch;
  const push = { send: () => Promise.resolve({ gone: [] }) };
  const verifyDeps = (s: MemoryFriendsStore): PennVerifyDeps => ({
    store: s,
    env,
    version,
    now: () => new Date(serverNow()),
    email: {
      sendCode: (to: string, code: string) => {
        mail.set(to, code);
        return Promise.resolve(true);
      },
    },
  });
  const friendsDeps = (s: MemoryFriendsStore): FriendsDeps => ({ store: s, push, env, version, now: () => new Date(serverNow()), fetchImpl: professorFetch });

  const violations: Violation[] = [];
  const seenViolations = new Set<string>();
  const violate = (rule: string, who: number[], detail: string) => {
    const key = `${rule}|${who.join(",")}|${detail}`;
    if (seenViolations.has(key)) return;
    seenViolations.add(key);
    violations.push({ round, rule, students: who, detail });
  };

  const phones = students.map(() => freshPhone());
  const unanswered = new Set<number>();
  const indexById = new Map(students.map((s) => [s.id, s.i]));
  const studentOfHash = new Map(students.map((s) => [s.hash, s.i]));
  // The oracle's own memory of what has happened. None of it is read from the
  // server; it follows from the world and from what the phones were told to do.
  const rows = new Map<string, number>(); // "a>b": a's upload held b's number while b was findable; when first
  const uploadedAt = new Map<number, number>(); // the student's last contact upload
  const blocked = new Set<string>(); // pairKey; survives leave and rejoin
  const suspended = new Set<number>();
  const reporters = new Map<number, Map<number, number>>();
  // Pairs that have actually become friends, noted at each strict check. A
  // switched-off student's counts cover these and nobody who joined later:
  // being findable is what it takes to become friends at all.
  const established = new Set<string>();
  const hidden = students.map(() => new Set<string>());
  const pastGone = new Set<number>(); // switched off: the server drops past classes
  const rejoinNext = new Set<number>();
  const turn = new Map<string, number>(); // pairKey -> who tapped last
  let tapsToday = new Map<number, number>();

  const active = (i: number) => phones[i].joined && phones[i].visible && !suspended.has(i);
  const mutual = (a: number, b: number) => students[a].byStudent.has(b) && students[b].byStudent.has(a);
  // By construction of the world, not by re-running the phone's name rule: only
  // an unrelated or somebody else's saved name must fail it.
  const nameAgrees = (a: number, b: number) => {
    const s = students[a].byStudent.get(b)!.style;
    return s !== "unrelated" && s !== "impostor";
  };
  /** Pairs "a>b" where a was asked about b and said yes. */
  const saidYes = new Set<string>();
  /** a has accepted b, by the name or by answering. */
  const nameOK = (a: number, b: number) => nameAgrees(a, b) || saidYes.has(`${a}>${b}`);
  /** Whether the student ever answers this question. A true owner does with
   *  probability 0.85, otherwise leaves it; a number that is somebody else's
   *  is always answered, with no. */
  const answers = (a: number, b: number) => students[a].byStudent.get(b)!.style === "impostor" || stream(seed, "answer", a, b)() < 0.85;
  const isBlocked = (a: number, b: number) => blocked.has(pairKey(a, b));
  const eligible = (a: number, b: number) =>
    a !== b && active(a) && active(b) && mutual(a, b) && !isBlocked(a, b) && nameOK(a, b) && nameOK(b, a);
  const friendsOf = (a: number) => students[a].cards.flatMap((c) => c.student !== undefined && eligible(a, c.student) ? [c.student] : []);
  const inboundWaiting = (i: number) => {
    if (!phones[i].joined || suspended.has(i)) return false;
    for (let x = 0; x < n; x++) {
      const made = rows.get(`${x}>${i}`);
      // Only a match made after the student's own last upload.
      if (made !== undefined && made > (uploadedAt.get(i) ?? -Infinity) && !rows.has(`${i}>${x}`) && active(x) && !isBlocked(x, i)) return true;
    }
    return false;
  };

  const requests: Record<string, number> = {};
  let largestHashes = 0, largestBytes = 0, totalUploads = 0, decided = 0, rejected = 0, samples = 0;
  let asked = 0, answeredYes = 0, impostorsRejected = 0;
  const taps = { sent: 0, waiting: 0, capped: 0 };
  const behaviour = { switchedOff: 0, hidAClass: 0, blocks: 0, reports: 0, suspended: 0, left: 0, rejoined: 0 };

  /** Scans one response body for anything the protocol says it can never hold.
   *  `own` is what the caller uploaded, the only hashes it may see again. */
  function scan(who: number | null, fn: string, action: string, text: string, own: Set<string>, ownMail: string | null) {
    const whoList = who === null ? [] : [who];
    const walk = (v: unknown, key: string) => {
      if (typeof v === "string") {
        if (/[0-9a-f]{64}/.test(v) && !(key === "hash" && own.has(v))) violate("privacy_hash", whoList, `${action} carried a hash that is not the caller's upload`);
        if (v.includes("@") && !(action === "status" && ownMail !== null && v === `${ownMail[0]}•••${ownMail.slice(ownMail.indexOf("@"))}`)) {
          violate("privacy_email", whoList, `${fn} ${action} carried an email address`);
        }
        if (/\+1\d{10}/.test(v)) violate("privacy_number", whoList, `${action} carried a phone number`);
        if (world.sectionValues.has(v)) violate("privacy_section", whoList, `${action} carried a section`);
        if (/Robotics/i.test(v)) violate("non_class_site", whoList, `${action} showed a site that is not a class`);
      } else if (Array.isArray(v)) {
        for (const item of v) walk(item, key);
      } else if (v && typeof v === "object") {
        for (const [k, item] of Object.entries(v)) {
          if (/section|room|meeting|^time$|phone|^email$/i.test(k) && !(action === "status" && k === "email")) {
            if (k !== "hasPhone") violate("privacy_field", whoList, `${action} carried the field ${k}`);
          }
          if (k === "nudge" && action !== "list") violate("nudge_placement", whoList, `nudge on ${action}`);
          walk(item, k);
        }
      }
    };
    walk(JSON.parse(text), "");
  }

  async function call(
    token: string,
    fn: "penn-verify" | "friends",
    body: Record<string, unknown>,
    opts: { who: number | null; phone?: boolean; on?: MemoryFriendsStore; own?: Set<string>; expect?: number[] },
  ): Promise<{ status: number; text: string; json: Record<string, unknown> }> {
    const action = String(body.action);
    const payload = JSON.stringify(body);
    const req = new Request(`http://box.invalid/functions/v1/${fn}`, {
      method: "POST",
      headers: { "content-type": "application/json", "x-smooth-version": "3.5.0", authorization: `Bearer local-${token}` },
      body: payload,
    });
    const target = opts.on ?? store;
    ticks++;
    const res = fn === "friends" ? await handleFriends(req, friendsDeps(target)) : await handlePennVerify(req, verifyDeps(target));
    const text = await res.text();
    if (opts.phone) {
      requests[action] = (requests[action] ?? 0) + 1;
      if (action === "match") {
        totalUploads++;
        largestHashes = Math.max(largestHashes, (body.hashes as string[]).length);
        largestBytes = Math.max(largestBytes, payload.length);
      }
    }
    const s = opts.who === null ? null : students[opts.who];
    scan(opts.who, fn, action, text, opts.own ?? new Set(s?.cardHashes ?? []), s?.email ?? null);
    // Every answer, not only the ones the end-of-open check sees: a phone
    // decides a candidate the moment it arrives, so a wrong one is gone again
    // before anyone else looks.
    if ((action === "list" || action === "match") && opts.who !== null && res.status === 200) {
      const answer = JSON.parse(text) as ListAnswer;
      for (const person of [...answer.candidates, ...answer.friends]) {
        const j = indexById.get(person.id)!;
        if (!mutual(opts.who, j)) violate("not_mutual", [opts.who, j], `${action} named someone without both numbers`);
        if (isBlocked(opts.who, j)) violate("blocked_visible", [opts.who, j], `blocked pair in ${action}`);
      }
    }
    if (!(opts.expect ?? [200]).includes(res.status)) {
      violate("unexpected_status", opts.who === null ? [] : [opts.who], `${action} answered ${res.status}`);
    }
    return { status: res.status, text, json: JSON.parse(text) };
  }

  const list = async (i: number, phone = false) =>
    (await call(students[i].name, "friends", { action: "list" }, { who: i, phone })).json as unknown as ListAnswer;

  /** `FriendsPassRules.nudgeIsNews` and the spent flag around it. */
  function nudgeIsNews(p: Phone, nudge: boolean, afterUpload = false): boolean {
    if (!variant.nudge) return false;
    const news = !afterUpload && nudge && !(variant.spentRule && p.spent);
    p.spent = !nudge ? false : afterUpload ? true : p.spent;
    return news;
  }

  /** `AppState.friendsPass`, step for step, as far as it talks to the server. */
  async function pass(i: number, force = false): Promise<void> {
    const s = students[i];
    const p = phones[i];
    if (!p.joined) return;
    if (!force && p.lastPass !== null && now - p.lastPass < 10 * MIN) return;
    p.lastPass = now;
    p.passes++;
    const ask = (body: Record<string, unknown>) => call(s.name, "friends", body, { who: i, phone: true });
    if (!p.visible) {
      await list(i, true);
      return;
    }
    const spacing = p.fastUntil !== null && now < p.fastUntil ? FAST_SPACING : FULL_SPACING;
    let fullDue = force || p.lastFull === null || now - p.lastFull >= spacing;
    let answer: ListAnswer | null = null;
    let forNudge = false;
    if (!fullDue) {
      answer = await list(i, true);
      if (nudgeIsNews(p, answer.nudge === true)) fullDue = forNudge = true;
      // Only a candidate not yet looked at: one waiting on the student does not.
      if (answer.candidates.some((c) => !p.questions.has(c.id))) fullDue = true;
    }
    const tagged = new Map<string, string>();
    let uploaded = false;
    if (fullDue) {
      for (let at = 0; at < s.cardHashes.length; at += BATCH) {
        const batch = s.cardHashes.slice(at, at + BATCH);
        answer = (await ask({ action: "match", hashes: batch })).json as unknown as ListAnswer;
        uploaded = true;
        uploadedAt.set(i, serverNow());
        for (const c of answer.candidates ?? []) if (c.hash) tagged.set(c.id, c.hash);
        if (active(i)) {
          for (const h of batch) {
            const other = studentOfHash.get(h);
            if (other !== undefined && other !== i && active(other) && !isBlocked(i, other) && !rows.has(`${i}>${other}`)) rows.set(`${i}>${other}`, serverNow());
          }
        }
      }
      p.lastFull = now;
      if (uploaded) p.uploads++;
    }
    if (!answer) answer = await list(i, true);
    // Asked outside the phone's own requests, so it is not counted as one: a
    // nudge that is still there right after an upload is one no upload answers.
    if (uploaded && (await list(i)).nudge === true) unanswered.add(i);
    if (forNudge) {
      answer = await list(i, true);
      nudgeIsNews(p, answer.nudge === true, true);
    }
    if (uploaded && answer.candidates.length > 0) {
      let any = false;
      for (const c of answer.candidates) {
        const hash = tagged.get(c.id);
        if (!hash) continue;
        const cards = s.cards.filter((_, k) => s.cardHashes[k] === hash);
        const yes = cards.some((card) => nameMatches(card.given, card.family, c.firstName));
        const other = indexById.get(c.id)!;
        if (yes !== nameAgrees(i, other)) violate("name_check", [i, other], "the phone's rule and the world disagree");
        if (!yes) {
          if (!p.questions.has(c.id)) {
            p.questions.set(c.id, p.passes);
            asked++;
          }
          continue;
        }
        p.questions.delete(c.id);
        await ask({ action: "confirm", userId: c.id });
        decided++;
        any = true;
      }
      if (any) answer = await list(i, true);
    }
    // "is this them?": seen on one open, answered by the next. A question
    // whose candidate has gone is dropped, as the phone drops it.
    for (const [id, since] of [...p.questions]) {
      if (!answer.candidates.some((c) => c.id === id)) {
        p.questions.delete(id);
        continue;
      }
      const other = indexById.get(id)!;
      if (since >= p.passes || !answers(i, other)) continue;
      const no = students[i].byStudent.get(other)!.style === "impostor";
      await ask({ action: no ? "reject" : "confirm", userId: id });
      p.questions.delete(id);
      decided++;
      if (no) {
        rejected++;
        impostorsRejected++;
      } else {
        answeredYes++;
        saidYes.add(`${i}>${other}`);
      }
    }
    // One `took` call for the current classes, then the past ones if unsent.
    await ask({ action: "took", codes: s.current });
    if (!p.pastSent) {
      await ask({ action: "past_courses", courses: s.past });
      p.pastSent = true;
    }
  }

  async function join(i: number): Promise<void> {
    const s = students[i];
    const p = phones[i] = freshPhone(phones[i].uploads);
    uploadedAt.delete(i); // a new profile has never uploaded
    const own = { who: i, phone: true };
    await call(s.name, "penn-verify", { action: "send", email: s.email }, own);
    await call(s.name, "penn-verify", { action: "check", email: s.email, code: mail.get(s.email) }, own);
    await call(s.name, "penn-verify", { action: "profile", firstName: s.first, lastName: s.last, phoneHash: s.hash, classYear: 2028 }, own);
    await call(s.name, "penn-verify", { action: "status" }, own);
    s.current.forEach((code, k) => store.setEnrollment(s.id, `c-${code}`, code, "A class", "fall 2026", new Date(now), s.sections[k]));
    if (s.club) store.setEnrollment(s.id, "c-club", "Robotics Club", "Robotics club", null, new Date(now));
    if (s.program) store.setEnrollment(s.id, "c-tap", "TAP 2028", "TAP 2028", null, new Date(now));
    await call(s.name, "friends", { action: "settings", visible: true }, own);
    p.joined = p.visible = true;
    p.fastUntil = now + FAST_WINDOW;
    pastGone.delete(i);
    // Hidden codes went with the old profile.
    hidden[i].clear();
    await pass(i, true);
  }

  // --- checking ------------------------------------------------------------------

  const joinedList = () => students.map((s) => s.i).filter((i) => phones[i].joined);

  function expectedShared(viewer: number, friend: number): string[] {
    const shared = students[friend].current.filter((c) => students[viewer].current.includes(c) && !hidden[friend].has(c));
    if (students[viewer].program && students[friend].program) shared.push("TAP 2028");
    return shared.sort();
  }

  /** `complete` also demands that every eligible pair is listed. `excuse` lets
   *  off a pair one of whose phones holds a spent nudge: PROTOCOL.md and
   *  `FriendsPassRules.nudgeIsNews` say such a phone waits for its ordinary
   *  spacing, so it is a delay and not a fault. */
  async function check(complete: boolean, excuse: boolean): Promise<Map<number, ListAnswer>> {
    const lists = new Map<number, ListAnswer>();
    for (const i of joinedList()) lists.set(i, await list(i));
    for (const [i, answer] of lists) {
      for (const person of [...answer.friends, ...answer.candidates]) {
        const j = indexById.get(person.id)!;
        if (!phones[j].joined) violate("left_still_listed", [i, j], "someone who left is listed");
        if (isBlocked(i, j)) violate("blocked_visible", [i, j], "blocked pair in list");
        if (!active(j)) violate("inactive_listed", [i, j], "a hidden or suspended student is listed");
        if (!mutual(i, j)) violate("not_mutual", [i, j], "listed without both numbers");
      }
      for (const f of answer.friends) {
        const j = indexById.get(f.id)!;
        if (mutual(i, j) && !(nameOK(i, j) && nameOK(j, i))) violate("name_failed_friend", [i, j], "friend despite a failed name check");
        const got = f.shared.map((c) => c.code).sort();
        if (got.join() !== expectedShared(i, j).join()) violate("shared_classes", [i, j], `shared ${got.join()} expected ${expectedShared(i, j).join()}`);
        const last = turn.get(pairKey(i, j));
        const state = last === undefined ? "can_send" : last === i ? "waiting" : "can_reply";
        if (f.boop !== state) violate("tap_state", [i, j], `shows ${f.boop}, expected ${state}`);
      }
      if (!active(i)) {
        if (answer.friends.length + answer.candidates.length + answer.boops.length > 0) violate("hidden_sees_names", [i], "a hidden or suspended student sees names");
        const want: Record<string, number> = {};
        // A switched-off student is counted against the friendships they had,
        // which are the eligible ones as if they were still on.
        if (!phones[i].visible && !suspended.has(i)) {
          for (const card of students[i].cards) {
            const j = card.student;
            if (j === undefined || !established.has(pairKey(i, j)) || !active(j)) continue;
            for (const c of expectedShared(i, j)) want[c] = (want[c] ?? 0) + 1;
          }
        }
        const show = (o: Record<string, number>) => JSON.stringify(Object.entries(o).sort());
        if (show(answer.locked ?? {}) !== show(want)) violate("locked_counts", [i], `locked ${show(answer.locked ?? {})} expected ${show(want)}`);
      } else if (answer.locked) {
        violate("locked_counts", [i], "a visible student got locked counts");
      }
      const nudge = inboundWaiting(i);
      if ((answer.nudge === true) !== nudge) violate("nudge", [i], `nudge ${answer.nudge === true}, expected ${nudge}`);
    }
    if (complete) {
      for (const [i, answer] of lists) {
        if (!active(i)) continue;
        const have = new Set(answer.friends.map((f) => indexById.get(f.id)!));
        for (const j of friendsOf(i)) {
          if (have.has(j)) continue;
          if (excuse && (phones[i].spent || phones[j].spent)) continue;
          violate("missing_friend", [i, j], excuse ? "not listed after open 2" : "not listed after open 4");
        }
        if (!excuse) for (const j of friendsOf(i)) established.add(pairKey(i, j));
      }
    }
    return lists;
  }

  /** `took`, `course`, `friend` and `boop` must obey the same rules as `list`. */
  async function checkClasses(): Promise<void> {
    const r = stream(seed, "classes", round);
    for (const i of joinedList()) {
      const s = students[i];
      const friends = active(i) ? friendsOf(i) : [];
      const answer = await call(s.name, "friends", { action: "took", codes: s.current }, { who: i });
      const got: string[] = [];
      for (const c of answer.json.courses as Array<{ code: string; took: Array<Person & { term: string }>; taking: Person[] }>) {
        for (const p of c.took) got.push(`took ${c.code} ${indexById.get(p.id)} ${p.term}`);
        for (const p of c.taking) got.push(`taking ${c.code} ${indexById.get(p.id)}`);
      }
      const want: string[] = [];
      for (const code of s.current) {
        for (const j of friends) {
          if (hidden[j].has(code)) continue;
          if (students[j].current.includes(code)) want.push(`taking ${code} ${j}`);
          if (!pastGone.has(j) && phones[j].pastSent) for (const past of students[j].past) if (past.code === code) want.push(`took ${code} ${j} ${past.term}`);
        }
      }
      if (got.sort().join() !== want.sort().join()) violate("took", [i], `took answered ${got.length} rows, expected ${want.length}`);
      if (r() > 0.15) continue;
      const code = pick(r, s.current);
      const course = await call(s.name, "friends", { action: "course", code }, { who: i });
      const there = (course.json.friends as Person[]).map((p) => indexById.get(p.id)!).sort();
      const should = friends.filter((j) => students[j].current.includes(code) && !hidden[j].has(code)).sort();
      if (there.join() !== should.join()) violate("course", [i], `course answered ${there.length}, expected ${should.length}`);
      if (friends.length === 0) continue;
      const j = pick(r, friends);
      const detail = await call(s.name, "friends", { action: "friend", userId: students[j].id }, { who: i, expect: [200, 404] });
      if (detail.status !== 200) violate("friend_detail", [i, j], `friend answered ${detail.status}`);
      else {
        for (const field of ["sharedNow", "tookYours", "bothTook"]) {
          for (const row of detail.json[field] as Array<{ code: string }>) {
            if (hidden[j].has(row.code)) violate("hidden_class", [i, j], `${field} showed a hidden class`);
          }
        }
      }
    }
    for (const key of blocked) {
      const [a, b] = key.split(":").map(Number);
      for (const [x, y] of [[a, b], [b, a]]) {
        if (!active(x)) continue;
        const res = await call(students[x].name, "friends", { action: "boop", userId: students[y].id, emoji: "👋" }, { who: x, expect: [404, 200, 409] });
        if (res.status !== 404) violate("blocked_tap", [x, y], `a blocked tap answered ${res.status}`);
      }
    }
  }

  function checkGone(i: number): void {
    const id = students[i].id;
    const left = [
      store.profiles.has(id),
      store.codes.has(id),
      store.past.has(id),
      store.hidden.has(id),
      store.avatars.has(id),
      [...store.matches.values()].some((m) => m.userId === id || m.otherId === id),
      [...store.blockRows.values()].some((b) => b.userId === id || b.blockedId === id),
      [...store.boops.values()].some((b) => b.userLo === id || b.userHi === id),
      store.reports.some((x) => x.reporterId === id || x.reportedId === id),
      [...store.tokens.values()].some((t) => t.userId === id),
      [...store.rates.keys()].some((k) => k.endsWith(`:${id}`)),
    ];
    if (left.some(Boolean)) violate("leave_left_rows", [i], `tables ${left.map((x, k) => (x ? k : "")).filter(String).join()}`);
  }

  // --- enumeration probes ---------------------------------------------------------

  /** A throwaway copy of the store, so a probe's own writes (the uploader's
   *  directed row, rate counters, a pending code) never reach the campus. */
  function clone(): MemoryFriendsStore {
    const copy = new MemoryFriendsStore(clock);
    const maps = ["rates", "codes", "profiles", "hidden", "past", "instructors", "matches", "blockRows", "boops", "tokens", "avatars", "tombstones", "blockTombstones"] as const;
    for (const name of maps) {
      const to = copy[name] as Map<string, unknown>;
      for (const [k, v] of store[name] as Map<string, unknown>) to.set(k, Array.isArray(v) ? [...v] : { ...(v as object) });
    }
    for (const e of store.enrollments) copy.enrollments.push({ ...e });
    copy.reports = store.reports.map((x) => ({ ...x }));
    return copy;
  }

  async function probes(count: number): Promise<void> {
    const r = stream(seed, "probe", round);
    const actives = joinedList().filter(active);
    if (actives.length < 2) return;
    for (let k = 0; k < count; k++) {
      const caller = pick(r, actives);
      const s = students[caller];
      const others = joinedList().filter((j) => j !== caller && !students[j].byStudent.has(caller));
      if (others.length === 0) continue;
      const target = pick(r, others);
      const base = s.cardHashes.slice(0, 200).filter((h) => h !== students[target].hash);
      const nobody = await sha256Hex(`+1717555${String(int(r, 0, 9999)).padStart(4, "0")}`);
      const run = async (extra: string) => {
        const on = clone();
        const own = new Set([...base, extra]);
        const match = await call(s.name, "friends", { action: "match", hashes: [...base, extra] }, { who: caller, on, own });
        const after = await call(s.name, "friends", { action: "list" }, { who: caller, on });
        return `${match.status} ${match.text} ${after.status} ${after.text}`;
      };
      samples++;
      if (await run(students[target].hash) !== await run(nobody)) violate("enumeration_match", [caller, target], "the answer tells a registered number apart");
      const send = async (email: string) => {
        const res = await call(`probe${k}`, "penn-verify", { action: "send", email }, { who: null, on: clone() });
        return `${res.status} ${res.text}`;
      };
      if (await send(students[target].email) !== await send(`nobody.here${k}@seas.upenn.edu`)) {
        violate("enumeration_email", [target], "send tells a registered address apart");
      }
    }
  }

  // --- behaviour -------------------------------------------------------------------

  async function tap(a: number, b: number): Promise<number> {
    const count = (tapsToday.get(a) ?? 0) + 1;
    tapsToday.set(a, count);
    const want = count > 30 ? 429 : turn.get(pairKey(a, b)) === a ? 409 : 200;
    const res = await call(students[a].name, "friends", { action: "boop", userId: students[b].id, emoji: "👋" }, { who: a, phone: true, expect: [200, 409, 429] });
    if (res.status !== want) violate("tap_rules", [a, b], `tap ${count} of the day answered ${res.status}, expected ${want}`);
    if (res.status === 200) {
      turn.set(pairKey(a, b), a);
      taps.sent++;
    } else if (res.status === 409) taps.waiting++;
    else taps.capped++;
    return res.status;
  }

  const forget = (a: number, b: number) => {
    rows.delete(`${a}>${b}`);
    rows.delete(`${b}>${a}`);
    turn.delete(pairKey(a, b));
    established.delete(pairKey(a, b));
    saidYes.delete(`${a}>${b}`);
    saidYes.delete(`${b}>${a}`);
  };

  async function reportBy(i: number, j: number): Promise<void> {
    await call(students[i].name, "friends", { action: "report", userId: students[j].id, reason: "other" }, { who: i, phone: true });
    behaviour.reports++;
    blocked.add(pairKey(i, j));
    forget(i, j);
    const who = reporters.get(j) ?? new Map<number, number>();
    who.set(i, now);
    reporters.set(j, who);
    if ([...who.values()].filter((at) => at >= now - 7 * 86_400_000).length >= 3 && !suspended.has(j)) {
      suspended.add(j);
      behaviour.suspended++;
    }
  }

  /** Chance alone rarely brings three reports down on one person, so once a
   *  run three friends of the same student all report them, to reach the hold. */
  async function pileOn(): Promise<void> {
    const target = joinedList().find((i) => active(i) && friendsOf(i).length >= 3);
    if (target === undefined) return;
    for (const i of friendsOf(target).slice(0, 3)) await reportBy(i, target);
  }

  /** Traits come from the student alone, so every variant of a seed decides the
   *  same things; the round a trait fires is a few days after joining. */
  async function behave(joinRound: number[]): Promise<void> {
    for (const i of shuffled(stream(seed, "behave", round), joinedList())) {
      if (!phones[i].joined) continue;
      const s = students[i];
      const t = stream(seed, "traits", i);
      const [off, hide, block, report, leave, rejoin] = [t() < 0.1, t() < 0.1, t() < 0.08, t() < 0.03, t() < 0.06, t() < 0.5];
      const due = (k: number) => round === Math.min(SCHEDULE.length - 1, joinRound[i] + 1 + (Math.floor(stream(seed, "when", i, k)() * 3)));
      const ask = (body: Record<string, unknown>) => call(s.name, "friends", body, { who: i, phone: true });
      const r = stream(seed, "choose", i, round);
      if (hide && due(1) && phones[i].visible) {
        const code = pick(r, s.current);
        await ask({ action: "settings", hiddenCourses: [code] });
        hidden[i].add(code);
        behaviour.hidAClass++;
      }
      if (block && due(2) && active(i)) {
        const friends = friendsOf(i);
        if (friends.length) {
          const j = pick(r, friends);
          await ask({ action: "block", userId: students[j].id });
          blocked.add(pairKey(i, j));
          behaviour.blocks++;
          forget(i, j);
        }
      }
      if (report && due(3) && active(i)) {
        // Reporters gang up on whoever has been reported before, so the
        // three-reporter hold is reached now and then.
        const friends = friendsOf(i);
        if (friends.length) await reportBy(i, friends.find((f) => reporters.has(f)) ?? pick(r, friends));
      }
      if (off && due(4) && phones[i].visible) {
        await ask({ action: "settings", visible: false });
        phones[i].visible = false;
        behaviour.switchedOff++;
        phones[i].pastSent = false;
        pastGone.add(i);
        const answer = await ask({ action: "match", hashes: s.cardHashes.slice(0, BATCH) });
        uploadedAt.set(i, serverNow());
        if ((answer.json.friends as unknown[]).length + (answer.json.candidates as unknown[]).length > 0) {
          violate("hidden_sees_names", [i], "match showed names to a hidden student");
        }
      }
      if (leave && due(5) && phones[i].joined) {
        await ask({ action: "leave" });
        phones[i] = freshPhone(phones[i].uploads);
        uploadedAt.delete(i);
        for (let j = 0; j < n; j++) forget(i, j);
        // The server drops reports by or about someone who leaves.
        behaviour.left++;
        reporters.delete(i);
        for (const who of reporters.values()) who.delete(i);
        if (rejoin) rejoinNext.add(i);
        checkGone(i);
      }
    }
  }

  async function tapping(): Promise<void> {
    const r = stream(seed, "taps", round);
    const actives = shuffled(r, joinedList().filter(active));
    let pingPonged = false;
    for (const a of actives) {
      if (r() > 0.25) continue;
      const friends = friendsOf(a);
      if (friends.length === 0) continue;
      const b = pick(r, friends);
      if (!pingPonged && round % 3 === 1 && !tapsToday.has(a) && !tapsToday.has(b)) {
        // One pair plays until the daily cap stops it.
        pingPonged = true;
        for (let k = 0; k < 80; k++) {
          const first = turn.get(pairKey(a, b)) === a ? b : a;
          if (await tap(first, first === a ? b : a) === 429) break;
        }
        continue;
      }
      await tap(a, b);
      await tap(a, b);
      if (r() < 0.6) {
        await tap(b, a);
        await call(students[b].name, "friends", { action: "boops_seen", userIds: [students[a].id] }, { who: b, phone: true });
      }
    }
  }

  // --- the rounds --------------------------------------------------------------------

  const joinRound = students.map(() => -1);
  const rounds: RoundMetrics[] = [];
  const untilSeen = { newAndEarlier: {} as Record<string, number>, bothNew: {} as Record<string, number> };
  let next = 0;

  for (round = 0; round < SCHEDULE.length; round++) {
    now = START + round * 86_400_000;
    tapsToday = new Map();
    for (const i of shuffled(stream(seed, "open0", round), joinedList())) await pass(i);

    now += 10 * MIN;
    const target = Math.max(1, Math.round(SCHEDULE[round] * n));
    behaviour.rejoined += rejoinNext.size;
    const newcomers = [...rejoinNext, ...world.order.slice(next, target)];
    next = Math.max(next, target);
    rejoinNext.clear();
    for (const i of newcomers) {
      await join(i);
      joinRound[i] = round;
    }
    const isNew = new Set(newcomers);
    const pending = new Map<string, [number, number]>();
    for (const i of newcomers) for (const j of friendsOf(i)) pending.set(pairKey(i, j), [i, j]);

    let lists = new Map<number, ListAnswer>();
    const offsets = [20, 35, 100, 115];
    for (let open = 1; open <= 4; open++) {
      now = START + round * 86_400_000 + offsets[open - 1] * MIN;
      for (const i of shuffled(stream(seed, "open", round, open), joinedList())) await pass(i);
      // Only the phone that honours the nudge promises anything by open 2.
      lists = await check(open === 4 || (open === 2 && variant.nudge), open === 2);
      const sees = (a: number, b: number) => lists.get(a)!.friends.some((f) => f.id === students[b].id);
      for (const [key, [a, b]] of pending) {
        if (!sees(a, b) || !sees(b, a)) continue;
        const bucket = isNew.has(a) && isNew.has(b) ? untilSeen.bothNew : untilSeen.newAndEarlier;
        bucket[open] = (bucket[open] ?? 0) + 1;
        pending.delete(key);
      }
    }
    for (const _ of pending) untilSeen.newAndEarlier.never = (untilSeen.newAndEarlier.never ?? 0) + 1;
    await checkClasses();
    if (probeEvery) await probes(Math.ceil(200 / (SCHEDULE.length - 1)));

    await behave(joinRound);
    if (round === 4) await pileOn();
    await check(true, false);
    await tapping();
    lists = await check(true, false);
    await checkClasses();
    rounds.push(measure(lists));
  }

  function measure(lists: Map<number, ListAnswer>): RoundMetrics {
    const joined = joinedList();
    const visible = joined.filter(active);
    const counts = visible.map((i) => lists.get(i)!.friends.length).sort((a, b) => a - b);
    const buckets: Record<string, number> = { "0": 0, "1": 0, "2-3": 0, "4-6": 0, "7+": 0 };
    for (const c of counts) buckets[c === 0 ? "0" : c === 1 ? "1" : c <= 3 ? "2-3" : c <= 6 ? "4-6" : "7+"]++;
    let cards = 0, withFriend = 0, lockedCards = 0, lockedShown = 0, mutualAll = 0, onSmooth = 0, seen = 0;
    for (const i of joined) {
      const answer = lists.get(i)!;
      for (const code of students[i].current) {
        if (active(i)) {
          cards++;
          if (answer.friends.some((f) => f.shared.some((c) => c.code === code))) withFriend++;
        } else if (!phones[i].visible) {
          lockedCards++;
          if ((answer.locked?.[code] ?? 0) > 0) lockedShown++;
        }
      }
      if (!active(i)) continue;
      const have = new Set(answer.friends.map((f) => f.id));
      for (const card of students[i].cards) {
        if (card.student === undefined || !mutual(i, card.student)) continue;
        if (card.style === "impostor" || students[card.student].byStudent.get(i)!.style === "impostor") continue;
        mutualAll++;
        if (phones[card.student].joined) onSmooth++;
        if (have.has(students[card.student].id)) seen++;
      }
    }
    const share = (a: number, b: number) => (b === 0 ? 0 : Math.round((a / b) * 1000) / 1000);
    return {
      round: round + 1,
      adoption: SCHEDULE[round],
      joined: joined.length,
      visible: visible.length,
      seeingAnyShare: share(counts.filter((c) => c > 0).length, visible.length),
      friendsMedian: counts.length ? counts[Math.floor(counts.length / 2)] : 0,
      friendsBuckets: buckets,
      cardsWithFriendShare: share(withFriend, cards),
      lockedCardShare: share(lockedShown, lockedCards),
      mutualOnSmoothShare: share(onSmooth, mutualAll),
      mutualSeenShare: share(seen, mutualAll),
    };
  }

  let pairs = 0, stuck = 0, oneSided = 0, theirUploads = 0;
  const withOne = new Set<number>();
  for (const s of students) {
    for (const j of s.byStudent.keys()) {
      if (!phones[s.i].joined || !phones[j].joined) continue;
      if (!students[j].byStudent.has(s.i)) {
        oneSided++;
        withOne.add(j); // j is the one whose nudge no upload can answer
      } else if (s.i < j && active(s.i) && active(j) && !isBlocked(s.i, j) && s.byStudent.get(j)!.style !== "impostor" &&
        students[j].byStudent.get(s.i)!.style !== "impostor") {
        pairs++;
        if (!nameOK(s.i, j) || !nameOK(j, s.i)) stuck++;
      }
    }
  }
  for (const i of withOne) theirUploads += phones[i].uploads;

  return {
    violations,
    metrics: {
      rounds,
      opensUntilSeen: untilSeen,
      nameCheck: {
        candidatesDecided: decided,
        rejected,
        asked,
        answeredYes,
        impostorsRejected,
        mutualPairsOnSmooth: pairs,
        stuckPairs: stuck,
        stuckShare: pairs ? Math.round((stuck / pairs) * 1000) / 1000 : 0,
      },
      oneSided: { directedContacts: oneSided, studentsWithOne: withOne.size, unanswerableNudge: unanswered.size, theirUploads },
      uploads: { total: totalUploads, largestHashes, largestBytes },
      requests,
      enumerationSamples: samples,
      taps,
      behaviour,
    },
  };
}

export interface CampusReport {
  seed: number;
  students: number;
  violations: Violation[];
  metrics: Metrics;
  /** The same campus with a phone that ignores `nudge`. */
  noNudge: Metrics;
  /** The same campus with a phone that never calls a nudge spent. */
  noSpent: Metrics;
}

export async function runCampus(options: { seed: number; students: number }): Promise<CampusReport> {
  const restore = installLocalOnlyFetch();
  // The handlers log a line per request. They are kept, not printed, because
  // the protocol promises those lines hold counts and action names only.
  const realLog = console.log, realError = console.error;
  const logged: string[] = [];
  console.log = console.error = (...args: unknown[]) => void logged.push(args.join(" "));
  try {
    const world = await makeWorld(options.seed, options.students);
    const base = await simulate(world, options.seed, { nudge: true, spentRule: true }, true);
    const noNudge = await simulate(world, options.seed, { nudge: false, spentRule: true }, false);
    const noSpent = await simulate(world, options.seed, { nudge: true, spentRule: false }, false);
    const violations = [
      ...base.violations,
      ...noNudge.violations.map((v) => ({ ...v, rule: `noNudge:${v.rule}` })),
      ...noSpent.violations.map((v) => ({ ...v, rule: `noSpent:${v.rule}` })),
    ];
    const secret = /[0-9a-f]{64}|@|\+1\d{10}|[0-9a-f]{8}-[0-9a-f]{4}-/;
    if (logged.some((line) => secret.test(line))) violations.push({ round: 0, rule: "log_secret", students: [], detail: "a log line held an id, hash, address or number" });
    return { seed: options.seed, students: options.students, violations, metrics: base.metrics, noNudge: noNudge.metrics, noSpent: noSpent.metrics };
  } finally {
    console.log = realLog;
    console.error = realError;
    restore();
  }
}

// --- the report --------------------------------------------------------------------

function render(report: CampusReport): string {
  const m = report.metrics;
  const pct = (x: number) => `${Math.round(x * 100)}%`;
  const row = (cells: Array<string | number>, widths: number[]) => cells.map((c, k) => String(c).padStart(widths[k])).join(" ");
  const w = [5, 6, 6, 7, 5, 24, 7, 7, 7, 6];
  const out = [
    `friends campus: ${report.students} students, seed ${report.seed}`,
    "",
    row(["round", "adopt", "joined", "see>=1", "med", "friends 0/1/2-3/4-6/7+", "cards", "locked", "onSm", "seen"], w),
    ...m.rounds.map((r) =>
      row([r.round, pct(r.adoption), r.joined, pct(r.seeingAnyShare), r.friendsMedian, Object.values(r.friendsBuckets).join("/"), pct(r.cardsWithFriendShare), pct(r.lockedCardShare), pct(r.mutualOnSmoothShare), pct(r.mutualSeenShare)], w)
    ),
    "  cards: (student, class) cards with a friend. locked: switched-off students' cards showing a count.",
    "  onSm/seen: a student's real mutual friends that are on Smooth / that they see.",
    "",
    "opens after a friend joins until both see each other (open 1,2 = +10,+25 min; 3,4 = +90,+105 min)",
  ];
  const opens = (label: string, o: Record<string, number>) => {
    const total = Object.values(o).reduce((a, b) => a + b, 0);
    return `  ${label.padEnd(34)}` + ["1", "2", "3", "4", "never"].map((k) => `${k}: ${pct(total ? (o[k] ?? 0) / total : 0).padStart(4)}`).join("  ") + `  (n=${total})`;
  };
  out.push(
    opens("earlier + new, with nudge", m.opensUntilSeen.newAndEarlier),
    opens("earlier + new, nudge ignored", report.noNudge.opensUntilSeen.newAndEarlier),
    opens("both new, with nudge", m.opensUntilSeen.bothNew),
    opens("both new, nudge ignored", report.noNudge.opensUntilSeen.bothNew),
    "",
    `name check: ${m.nameCheck.candidatesDecided} candidates decided, ${m.nameCheck.rejected} rejected; ` +
      `${m.nameCheck.asked} asked "is this them?", ${m.nameCheck.answeredYes} yes, ${m.nameCheck.impostorsRejected} impostors refused; ` +
      `${m.nameCheck.stuckPairs} of ${m.nameCheck.mutualPairsOnSmooth} true friend pairs (${pct(m.nameCheck.stuckShare)}) stuck behind a saved name`,
    `one-sided contacts: ${m.oneSided.directedContacts}; ${m.oneSided.studentsWithOne} students are on the receiving end of one`,
    `  students whose nudge survived their own upload: ${m.oneSided.unanswerableNudge}`,
    `  uploads by those students: ${m.oneSided.theirUploads} with the spent rule, ${report.noSpent.oneSided.theirUploads} without it`,
    `uploads in all: ${m.uploads.total} (nudge ignored ${report.noNudge.uploads.total}, no spent rule ${report.noSpent.uploads.total}); ` +
      `largest ${m.uploads.largestHashes} hashes, ${Math.round(m.uploads.largestBytes / 1024)} KB`,
    `taps: ${m.taps.sent} sent, ${m.taps.waiting} refused as waiting, ${m.taps.capped} stopped by the daily cap`,
    `behaviour: ${m.behaviour.switchedOff} switched off, ${m.behaviour.hidAClass} hid a class, ${m.behaviour.blocks} blocks, ` +
      `${m.behaviour.reports} reports (${m.behaviour.suspended} suspended), ${m.behaviour.left} left, ${m.behaviour.rejoined} rejoined`,
    `enumeration samples: ${m.enumerationSamples} (match and send, each against an unregistered twin)`,
    "requests by phones: " + Object.entries(m.requests).sort((a, b) => b[1] - a[1]).map(([k, v]) => `${k} ${v}`).join(", "),
    "",
    `violations: ${report.violations.length}`,
  );
  const byRule = new Map<string, Violation[]>();
  for (const v of report.violations) byRule.set(v.rule, [...(byRule.get(v.rule) ?? []), v]);
  for (const [rule, list] of byRule) {
    const v = list[0];
    out.push(`  ${rule} x${list.length}: first in round ${v.round + 1}, students ${v.students.join(",")}: ${v.detail}`);
  }
  return out.join("\n");
}

if (import.meta.main) {
  const arg = (name: string, fallback: string) => {
    const i = Deno.args.indexOf(name);
    return i >= 0 && i + 1 < Deno.args.length ? Deno.args[i + 1] : fallback;
  };
  const students = Number(arg("--students", "300"));
  const seed = Number(arg("--seed", "1"));
  if (!Number.isInteger(students) || students < 10 || students > 5000 || !Number.isInteger(seed)) {
    console.error("usage: friends-campus.ts [--seed N] [--students 10..5000] [--out report.json]");
    Deno.exit(2);
  }
  const report = await runCampus({ seed, students });
  console.log(render(report));
  const out = arg("--out", "");
  if (out) await Deno.writeTextFile(out, JSON.stringify(report, null, 2) + "\n");
  if (report.violations.length > 0) Deno.exit(1);
}
