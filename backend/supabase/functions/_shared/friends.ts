// The rules of "friends in your classes" (docs/FRIENDS_BACKEND.md): constants,
// pure validation, the eligibility words and every action the two functions
// answer. It sits on top of the `FriendsStore` interface and nothing else, so
// the memory store's tests run exactly the code production runs.
//
// Three ideas carry the whole privacy argument, and each is enforced HERE and
// not in a handler or a query, so a test can break it:
//
//   1. The server keeps directed rows for USERS only. A phone uploads the
//      hashes of its contacts; the server answers nothing about a number
//      unless that number belongs to an active user who uploaded the
//      caller's number back. The wrong version is "tell the caller which of
//      their contacts use Smooth": that is an enumeration oracle for phone
//      numbers.
//   2. A person is a candidate or a friend only while they are ACTIVE (named,
//      holding a number, visible, not suspended). Turning visibility off
//      removes someone from every answer at once, without deleting a row.
//   3. Every response is built field by field from the shapes below. Nothing
//      is passed through from a row, so a column added to a table later can
//      never reach a phone by accident.
import type { CourseRow, FriendProfile, FriendsStore, PushTokenRow, ReportReason } from "./friendsStore.ts";
import type { EmailSender } from "./email.ts";
import { HttpError } from "./http.ts";
import {
  instructorsFor,
  type ProfessorOptions,
  ProfessorResolver,
  type ProfessorWant,
  sharesInstructor,
  termToSemester,
} from "./friendProfessors.ts";
import { academicSemester } from "./catalog.ts";

// --- constants ---------------------------------------------------------------

export const CODE_TTL_MS = 10 * 60 * 1000;
export const CODE_MAX_ATTEMPTS = 5;
export const SEND_PER_ACCOUNT_PER_HOUR = 5;
export const SEND_PER_ADDRESS_PER_HOUR = 3;
export const CHECK_PER_HOUR = 20;
/** Across every account: a six-digit code has a million values, and one
 *  account's five tries are no limit at all if an attacker may open accounts. */
export const CHECK_PER_ADDRESS_PER_HOUR = 10;
export const MATCH_MAX_HASHES = 1000;
export const MATCH_CALLS_PER_HOUR = 12;
export const BOOP_DAILY_CAP = 30;
export const REPORTS_PER_DAY = 10;
export const AUTO_HOLD_REPORTERS = 3;
export const AUTO_HOLD_WINDOW_MS = 7 * 24 * 60 * 60 * 1000;
export const PAST_MAX = 80;
export const HIDDEN_MAX = 60;
export const TOOK_MAX_CODES = 60;
export const SEEN_MAX_IDS = 200;
export const CURRENT_WINDOW_MS = 45 * 24 * 60 * 60 * 1000;
export const NAME_CHANGE_LOCK_MS = 30 * 24 * 60 * 60 * 1000;
export const STALE_MATCH_MS = 90 * 24 * 60 * 60 * 1000;
export const HOUR_SECONDS = 3600;
export const DAY_SECONDS = 86400;
/** A picture is resized on the phone; this is the server's own ceiling, also
 *  the table's check. */
export const AVATAR_MAX_BYTES = 65536;
export const AVATAR_MIN_BYTES = 4;
export const AVATAR_SETS_PER_DAY = 10;
/** Base64 of the largest picture: ceil(65536 / 3) * 4. Anything longer is
 *  refused before it is decoded. */
const AVATAR_MAX_BASE64 = 87384;
const BASE64 = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;

export const BOOP_EMOJI: readonly string[] = ["👋", "🫶", "😂", "🔥", "💀", "📚", "☕", "🍕", "🎉", "😴", "🙏", "👀"];
export const REPORT_REASONS: readonly string[] = ["impersonation", "harassment", "not_a_student", "other"];

/** `alumni.upenn.edu` is absent on purpose: an alumnus is not a current student. */
export const ALLOWED_EMAIL_HOSTS: readonly string[] = [
  "upenn.edu",
  "seas.upenn.edu",
  "sas.upenn.edu",
  "wharton.upenn.edu",
  "nursing.upenn.edu",
  "design.upenn.edu",
];

// --- crypto ------------------------------------------------------------------

const encoder = new TextEncoder();

export function toHex(bytes: Uint8Array): string {
  let out = "";
  for (const b of bytes) out += b.toString(16).padStart(2, "0");
  return out;
}

/** Imports the pepper once, so a 1,000-hash upload is one import and not
 *  1,000. Returns a function from message to lowercase hex HMAC-SHA256. */
export async function makeHmac(pepper: string): Promise<(message: string) => Promise<string>> {
  const key = await crypto.subtle.importKey("raw", encoder.encode(pepper), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return async (message: string) => toHex(new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(message))));
}

export async function hmacHex(pepper: string, message: string): Promise<string> {
  return (await makeHmac(pepper))(message);
}

/** Constant-time comparison of two strings (the code HMAC). The length
 *  difference is folded into the result instead of returning early. */
export function constantTimeEqual(a: string, b: string): boolean {
  const x = encoder.encode(a);
  const y = encoder.encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

/** The pepper is a function secret. Without it every number would be hashed
 *  with nothing secret in it, which is the dump-and-brute-force case the
 *  pepper exists to stop, so a missing or short one is a hard 500. */
export function requirePepper(env: (key: string) => string | undefined): string {
  const pepper = env("LHF_FRIENDS_PEPPER");
  if (!pepper || pepper.length < 32) {
    throw new HttpError(500, "server_misconfigured", "friends is not configured");
  }
  return pepper;
}

/** Six digits, uniform. `value % 1_000_000` of a raw 32-bit number is biased
 *  toward the low codes, so values above the largest whole multiple are
 *  drawn again. */
export function generateCode(): string {
  const limit = 4_294_000_000; // floor(2^32 / 1e6) * 1e6
  const buffer = new Uint32Array(1);
  for (;;) {
    crypto.getRandomValues(buffer);
    if (buffer[0] < limit) return String(buffer[0] % 1_000_000).padStart(6, "0");
  }
}

// --- pure validation ----------------------------------------------------------

const LOCAL_PART = /^[a-z0-9][a-z0-9._-]{0,63}$/;
const COURSE_CODE = /^[A-Z]{2,5} \d{3,4}[A-Z]?$/;
const PHONE_HASH = /^[0-9a-f]{64}$/;
const NAME_CHARS = /^[\p{L} .'’-]+$/u;
const PAST_SECTION = /^[0-9]{1,4}$/;
const PUSH_TOKEN = /^[0-9a-fA-F]{64,200}$/;

/** Lowercase and trim, then the host must be on the list and the local part
 *  plain. Returns null for anything else. */
export function normalizeEmail(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const email = raw.trim().toLowerCase();
  if (email.length > 254) return null;
  const at = email.indexOf("@");
  if (at <= 0 || at !== email.lastIndexOf("@")) return null;
  if (!LOCAL_PART.test(email.slice(0, at))) return null;
  if (!ALLOWED_EMAIL_HOSTS.includes(email.slice(at + 1))) return null;
  return email;
}

/** The mailbox, whatever the allowed host: `x@seas.upenn.edu` and
 *  `x@upenn.edu` reach the same inbox, so they are one identity. Takes an
 *  address `normalizeEmail` already accepted. */
export function canonicalEmail(email: string): string {
  return `${email.slice(0, email.indexOf("@"))}@upenn.edu`;
}

/** HMAC(pepper, "email:" + canonical address): the mailbox's key, used for
 *  the one-profile-per-mailbox rule, the per-address limits and the
 *  tombstones. Never an address in the database. */
export function emailKeyOf(sign: (message: string) => Promise<string>, email: string): Promise<string> {
  return sign(`email:${canonicalEmail(email)}`);
}

export function maskEmail(email: string): string {
  const at = email.indexOf("@");
  return `${email.slice(0, 1)}•••${email.slice(at)}`;
}

/** "cis2400", "CIS-2400", "cis 2400" are all "CIS 2400". Anything else is
 *  null, and a Canvas site whose code is null is not a class (a club, a
 *  program site): it is dropped from every result. */
export function normalizeCourseCode(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const m = /^([A-Za-z]{2,5})[\s-]*(\d{3,4}[A-Za-z]?)$/.exec(raw.trim());
  if (!m) return null;
  const code = `${m[1].toUpperCase()} ${m[2].toUpperCase()}`;
  return COURSE_CODE.test(code) ? code : null;
}

/** Free text from the phone ("Fall 2025"), trimmed and lowercased. */
export function normalizeTerm(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const term = raw.trim().toLowerCase();
  if (term.length === 0 || term.length > 24) return null;
  return term;
}

export function validatePhoneHash(raw: unknown): string | null {
  return typeof raw === "string" && PHONE_HASH.test(raw) ? raw : null;
}

/** One half of a name: 1 to 40 characters once trimmed, letters of any
 *  script plus space, hyphen, apostrophe and period, and at least one letter. */
export function validateNamePart(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const name = raw.trim();
  if (name.length === 0 || [...name].length > 40) return null;
  if (!NAME_CHARS.test(name) || !/\p{L}/u.test(name)) return null;
  return name;
}

function normalizedCodeList(raw: unknown[], max: number): string[] {
  const out: string[] = [];
  for (const item of raw.slice(0, 500)) {
    const code = normalizeCourseCode(item);
    if (code && !out.includes(code)) out.push(code);
    if (out.length >= max) break;
  }
  return out;
}

// --- eligibility words --------------------------------------------------------

/** Named, holding a number (held, not contested), visible, not suspended. */
export function isActive(p: FriendProfile | null | undefined): p is FriendProfile {
  return !!p && !!p.firstName && !!p.phoneHmac && p.visible && p.suspendedAt === null;
}

export type BoopState = "can_send" | "waiting" | "can_reply";

// --- contexts and shapes ------------------------------------------------------

export interface BoopPusher {
  /** `kind` names the payload's `lhf` type; absent means a boop. */
  send(tokens: PushTokenRow[], body: string, now: number, kind?: PushKind): Promise<{ gone: string[] }>;
}

/** What the phone reads in the push's `lhf` field to tell the two apart. */
export type PushKind = "boop" | "friend_joined";

export interface VerifyContext {
  store: FriendsStore;
  pepper: string;
  now: Date;
  email: EmailSender;
  /** Tests give a fixed code. */
  randomCode?: () => string;
}

export interface FriendsContext {
  store: FriendsStore;
  pepper: string;
  now: Date;
  push?: BoopPusher;
  pushEnabled?: boolean;
  /** One counts-only line per request; never a hash, id, name or emoji. */
  log?: (line: string) => void;
  /** Turns on "took it with your professor" (`sameProfessor`). Absent means
   *  the flag is never computed and no Penn Labs request is made. */
  professors?: ProfessorOptions;
}

export interface PersonShape {
  id: string;
  firstName: string;
  lastName: string;
  /** Only on a candidate in a `match` answer: the caller's own uploaded
   *  hash that matched this person. */
  hash?: string;
  /** The version of this person's picture, only on a confirmed friend and
   *  only when they have one. Absent otherwise (never null), so a person
   *  without a picture looks exactly as before. */
  avatar?: number;
}
export interface SharedShape {
  code: string;
  name: string | null;
  term: string | null;
}
export interface FriendShape extends PersonShape {
  classYear: number | null;
  shared: SharedShape[];
  boop: BoopState;
}
export interface BoopInShape {
  from: string;
  emoji: string;
  at: string;
}
export interface ListShape {
  candidates: PersonShape[];
  friends: FriendShape[];
  boops: BoopInShape[];
  /** Only for a caller who is signed up but not visible: how many people
   *  would be in their friends list for each of their current classes, by
   *  course code. Counts only. Absent for a visible caller, for a caller
   *  with no profile or a suspended one, and when no class has anyone. */
  locked?: Record<string, number>;
  /** Only on a `list` answer, only ever `true`: someone who has the caller's
   *  number has uploaded it since the caller's own last upload, and the
   *  caller has no row back, so the phone should upload now. No identity, no
   *  count. */
  nudge?: true;
}

function person(p: FriendProfile): PersonShape {
  return { id: p.userId, firstName: p.firstName ?? "", lastName: p.lastName ?? "" };
}

function byName(a: FriendProfile, b: FriendProfile): number {
  const x = `${a.firstName ?? ""}\u0000${a.lastName ?? ""}\u0000${a.userId}`;
  const y = `${b.firstName ?? ""}\u0000${b.lastName ?? ""}\u0000${b.userId}`;
  return x < y ? -1 : x > y ? 1 : 0;
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function bad(message: string): HttpError {
  return new HttpError(400, "bad_request", message);
}

const INVALID_CODE = (): HttpError => new HttpError(400, "invalid_code", "that code didn't work");

// =============================================================================
// penn-verify
// =============================================================================

/** `send`. Answers `{sent: true}` for every well-formed Penn address, owned
 *  by another account or not: saying "that address is taken" would let
 *  anyone ask whether a given student uses Smooth. The per-address limit is
 *  silent for the same reason (a visible limit says the address was mailed
 *  three times). The per-account limit is about the caller and says so. */
export async function sendEmailCode(ctx: VerifyContext, userId: string, input: Record<string, unknown>): Promise<{ sent: true }> {
  const email = normalizeEmail(input.email);
  if (!email) throw bad("use your Penn email address");

  if (!(await ctx.store.rateCheck(`send:u:${userId}`, SEND_PER_ACCOUNT_PER_HOUR, HOUR_SECONDS))) {
    throw new HttpError(429, "rate_limited", "too many codes requested; try again later");
  }
  const sign = await makeHmac(ctx.pepper);
  const addressKey = await emailKeyOf(sign, email);
  if (!(await ctx.store.rateCheck(`send:e:${addressKey}`, SEND_PER_ADDRESS_PER_HOUR, HOUR_SECONDS))) {
    return { sent: true };
  }

  const code = (ctx.randomCode ?? generateCode)();
  await ctx.store.putCode({
    userId,
    email,
    codeHmac: await sign(`code:${userId}:${email}:${code}`),
    expiresAt: new Date(ctx.now.getTime() + CODE_TTL_MS),
    attempts: 0,
  });
  const delivered = await ctx.email.sendCode(email, code);
  if (!delivered) {
    await ctx.store.deleteCode(userId);
    throw new HttpError(502, "email_failed", "couldn't send the email; try again");
  }
  return { sent: true };
}

/** `check`. Every failure that is not rate limiting is the SAME response:
 *  the caller must not learn whether a code exists, was too old, or was
 *  merely wrong. The wrong version returns "expired" for an old code, which
 *  tells a guesser the address was mailed recently. */
export async function checkEmailCode(ctx: VerifyContext, userId: string, input: Record<string, unknown>): Promise<{ verified: true }> {
  if (!(await ctx.store.rateCheck(`check:u:${userId}`, CHECK_PER_HOUR, HOUR_SECONDS))) {
    throw new HttpError(429, "rate_limited", "too many tries; try again later");
  }
  const email = normalizeEmail(input.email);
  const code = typeof input.code === "string" ? input.code.trim() : "";
  if (!email || !/^\d{6}$/.test(code)) throw INVALID_CODE();

  const sign = await makeHmac(ctx.pepper);
  const emailKey = await emailKeyOf(sign, email);
  // Across accounts, and answered with the same 400 as any other failure: a
  // 429 here would tell an attacker the address is being watched, and one
  // shape is the point of this function.
  if (!(await ctx.store.rateCheck(`check:e:${emailKey}`, CHECK_PER_ADDRESS_PER_HOUR, HOUR_SECONDS))) throw INVALID_CODE();

  const pending = await ctx.store.getCode(userId);
  if (!pending) throw INVALID_CODE();
  if (ctx.now.getTime() >= pending.expiresAt.getTime()) {
    await ctx.store.deleteCode(userId);
    throw INVALID_CODE();
  }
  if (pending.email !== email) throw INVALID_CODE();

  // Count the try BEFORE looking at the code. The wrong version compares
  // first and bumps only a wrong answer, so twenty parallel requests all read
  // "0 attempts" and all get compared. The bump is atomic and hands each
  // request its own number: the sixth and later fail whatever they carry, and
  // a correct code on try one to five still works.
  const attempts = await ctx.store.bumpCodeAttempts(userId);
  if (attempts === 0 || attempts > CODE_MAX_ATTEMPTS) {
    await ctx.store.deleteCode(userId);
    throw INVALID_CODE();
  }
  const expected = await sign(`code:${userId}:${email}:${code}`);
  if (!constantTimeEqual(expected, pending.codeHmac)) {
    // Delete at the limit so the right code stops working after five wrong
    // ones; leaving the row would let a patient guesser keep going.
    if (attempts >= CODE_MAX_ATTEMPTS) await ctx.store.deleteCode(userId);
    throw INVALID_CODE();
  }

  await ctx.store.deleteCode(userId);
  const own = await ctx.store.getProfile(userId);
  if (own && own.emailKey === emailKey) return { verified: true };

  // A reinstall makes a new anonymous account; the email proves it is the
  // same student, so the old account's profile (and with it every friends
  // row about it) goes and the student starts clean. The wrong version
  // keeps both and leaves two profiles for one person. The holder is found
  // by MAILBOX, not by the typed address: x@seas.upenn.edu and x@upenn.edu
  // are one inbox. A suspension and the blocks on either side are remembered
  // by the store across this delete and create, so the student does not
  // start cleaner than they were.
  const holder = await ctx.store.profileByEmailKey(emailKey);
  if (holder && holder.userId !== userId) await ctx.store.deleteProfile(holder.userId);
  if (own) await ctx.store.deleteProfile(userId);
  await ctx.store.createProfile(userId, email, emailKey, ctx.now);
  return { verified: true };
}

/** `profile`: name, phone and class year. Everything is validated before
 *  anything is written, so a bad field never leaves half an update. */
export async function setProfile(
  ctx: { store: FriendsStore; pepper: string; now: Date },
  userId: string,
  input: Record<string, unknown>,
): Promise<{ ok: true }> {
  const profile = await ctx.store.getProfile(userId);
  if (!profile) throw new HttpError(409, "not_verified", "verify your Penn email first");

  let name: { first: string; last: string } | null = null;
  if (input.firstName !== undefined || input.lastName !== undefined) {
    const first = validateNamePart(input.firstName);
    const last = validateNamePart(input.lastName);
    if (!first || !last) throw bad("name must be letters, 1 to 40 characters each");
    name = { first, last };
  }
  let phone: string | null = null;
  if (input.phoneHash !== undefined) {
    phone = validatePhoneHash(input.phoneHash);
    if (!phone) throw bad("phoneHash must be 64 lowercase hex characters");
  }
  let classYear: number | null | undefined;
  if (input.classYear !== undefined) {
    const y = input.classYear;
    if (y === null) classYear = null;
    else if (typeof y === "number" && Number.isInteger(y) && y >= 2020 && y <= 2040) classYear = y;
    else throw bad("classYear must be a year from 2020 to 2040");
  }

  if (name) {
    const changed = profile.firstName !== name.first || profile.lastName !== name.last;
    if (profile.firstName === null || profile.lastName === null) {
      await ctx.store.setName(userId, name.first, name.last, ctx.now);
    } else if (changed) {
      // The lock exists because a friendship is confirmed by comparing names:
      // renaming freely would let someone become "Maya R." after being
      // confirmed as someone else. A change also wipes every match row about
      // the user, so everyone checks the new name.
      const since = profile.nameSetAt ? ctx.now.getTime() - profile.nameSetAt.getTime() : NAME_CHANGE_LOCK_MS;
      if (since < NAME_CHANGE_LOCK_MS) throw new HttpError(409, "name_locked", "your name can be changed once every 30 days");
      await ctx.store.setName(userId, name.first, name.last, ctx.now);
      await ctx.store.deleteMatchesOf(userId);
    }
  }
  // "held" and "contested" are the same answer: telling a student their
  // number is already taken would confirm that someone else uses it.
  if (phone) {
    const phoneHmac = await hmacHex(ctx.pepper, `phone:${phone}`);
    // Matches are deliberately NOT reset when the number changes. A reset
    // only on a successful move would be an oracle: a claim that is parked
    // (the number is someone else's) leaves the caller's lists alone, a
    // claim that succeeds would empty them, so a caller with one friend
    // could learn whether any number is registered by trying to move to it.
    // The cost is small: a friendship made on the old number stays, and it
    // was made by two people who had each other's numbers and checked names.
    await ctx.store.claimPhone(userId, phoneHmac, ctx.now);
  }
  if (classYear !== undefined) await ctx.store.setClassYear(userId, classYear);
  return { ok: true };
}

export interface StatusShape {
  verified: boolean;
  email: string | null;
  firstName: string | null;
  lastName: string | null;
  hasPhone: boolean;
  visible: boolean;
  classYear: number | null;
  nameLockedUntil: string | null;
  /** The caller's own picture version; absent when they have none. */
  avatar?: number;
}

export async function statusOf(ctx: { store: FriendsStore; now: Date }, userId: string): Promise<StatusShape> {
  const p = await ctx.store.getProfile(userId);
  if (!p) {
    return { verified: false, email: null, firstName: null, lastName: null, hasPhone: false, visible: false, classYear: null, nameLockedUntil: null };
  }
  const lockEnds = p.nameSetAt ? p.nameSetAt.getTime() + NAME_CHANGE_LOCK_MS : 0;
  const avatar = (await ctx.store.avatarVersions([userId])).get(userId);
  const status: StatusShape = {
    verified: true,
    email: maskEmail(p.email),
    firstName: p.firstName,
    lastName: p.lastName,
    hasPhone: p.phoneHmac !== null || p.phoneClaimHmac !== null,
    visible: p.visible,
    classYear: p.classYear,
    nameLockedUntil: lockEnds > ctx.now.getTime() ? new Date(lockEnds).toISOString() : null,
  };
  if (avatar !== undefined) status.avatar = avatar;
  return status;
}

/** `leave`: never gated by the kill switch or the version floor, because a
 *  student must always be able to take their data off the server. */
export async function leaveFriends(store: FriendsStore, userId: string): Promise<{ left: true }> {
  await store.deleteProfile(userId);
  await store.deleteCode(userId);
  await store.deletePushTokens(userId);
  return { left: true };
}

// =============================================================================
// friends: relations
// =============================================================================

interface Relations {
  candidates: FriendProfile[];
  friends: FriendProfile[];
  /** Ids the caller blocked. */
  blocked: string[];
}

/** Who the caller may see. A candidate: both directed rows exist, both are
 *  active, nobody blocked anybody, and the caller has not decided. A friend:
 *  both rows are confirmed. A caller who is not active sees nothing and is
 *  told nothing. */
async function loadRelations(store: FriendsStore, self: FriendProfile): Promise<Relations> {
  const none: Relations = { candidates: [], friends: [], blocked: [] };
  if (!isActive(self)) return none;
  const [fromRows, blocks] = await Promise.all([store.matchesFrom(self.userId), store.blocks(self.userId)]);
  const out: Relations = { candidates: [], friends: [], blocked: blocks.blocked };
  const hidden = new Set<string>([...blocks.blocked, ...blocks.blockedBy]);
  const ids = fromRows.map((r) => r.otherId).filter((id) => id !== self.userId && !hidden.has(id));
  if (ids.length === 0) return out;
  const toRows = await store.matchesTo(self.userId, ids);
  const toBy = new Map(toRows.map((r) => [r.userId, r]));
  const fromBy = new Map(fromRows.map((r) => [r.otherId, r]));
  const mutual = ids.filter((id) => toBy.has(id));
  if (mutual.length === 0) return out;
  const profiles = (await store.getProfiles(mutual)).filter((p) => isActive(p)).sort(byName);
  for (const p of profiles) {
    const mine = fromBy.get(p.userId);
    const theirs = toBy.get(p.userId);
    if (!mine || !theirs) continue;
    if (mine.confirmedAt && theirs.confirmedAt) out.friends.push(p);
    else if (!mine.confirmedAt && !mine.rejectedAt) out.candidates.push(p);
  }
  return out;
}

interface ClassRow {
  userId: string;
  courseId: string | null;
  code: string;
  name: string | null;
  term: string | null;
  /** Only for the professor comparison; no answer shape copies it. */
  section?: string;
}

/** Drops every Canvas site that is not a class (its code does not
 *  normalise) and puts the rest in the normal form. */
function classRows(rows: CourseRow[]): ClassRow[] {
  const out: ClassRow[] = [];
  for (const r of rows) {
    const code = normalizeCourseCode(r.code);
    if (code) out.push({ userId: r.userId, courseId: r.courseId, code, name: r.name, term: r.term, ...(r.section ? { section: r.section } : {}) });
  }
  return out;
}

function hides(hidden: Map<string, string[]>, userId: string, code: string): boolean {
  return (hidden.get(userId) ?? []).includes(code);
}

function currentSince(now: Date): Date {
  return new Date(now.getTime() - CURRENT_WINDOW_MS);
}

/** The classes two people are in right now, by Canvas course id, minus the
 *  codes the friend hid. Only code, name and term: never a time or a room. */
function sharedNow(friendId: string, current: ClassRow[], selfCourseIds: Set<string>, hidden: Map<string, string[]>): SharedShape[] {
  const seen = new Set<string>();
  const out: SharedShape[] = [];
  for (const r of current) {
    if (r.userId !== friendId || r.courseId === null || !selfCourseIds.has(r.courseId)) continue;
    if (hides(hidden, friendId, r.code) || seen.has(r.courseId)) continue;
    seen.add(r.courseId);
    out.push({ code: r.code, name: r.name, term: r.term });
  }
  return out.sort((a, b) => (a.code < b.code ? -1 : a.code > b.code ? 1 : 0));
}

function boopStateFor(rows: Array<{ userLo: string; userHi: string; lastFrom: string }>, selfId: string, friendId: string): BoopState {
  const row = rows.find((r) => (r.userLo === selfId && r.userHi === friendId) || (r.userLo === friendId && r.userHi === selfId));
  if (!row) return "can_send";
  return row.lastFrom === selfId ? "waiting" : "can_reply";
}

/** Adds `avatar: <version>` to each person who has a picture, with one store
 *  call for the whole array. Only ever called on CONFIRMED friends, who came
 *  out of `loadRelations` (active, not blocked, not suspended): a candidate
 *  has not been confirmed by the caller, so their picture is not shown. */
async function attachAvatars(store: FriendsStore, people: PersonShape[]): Promise<void> {
  if (people.length === 0) return;
  const versions = await store.avatarVersions(people.map((p) => p.id));
  for (const p of people) {
    const v = versions.get(p.id);
    if (v !== undefined) p.avatar = v;
  }
}

/** The classes each friend shares with the caller right now (`sharedNow`),
 *  for `list` and for the locked counts, so both read the same rule. */
async function sharedByFriend(ctx: FriendsContext, selfId: string, friendIds: string[]): Promise<Map<string, SharedShape[]>> {
  const out = new Map<string, SharedShape[]>();
  if (friendIds.length === 0) return out;
  const [courseRows, hidden] = await Promise.all([
    ctx.store.currentCourses([selfId, ...friendIds], currentSince(ctx.now)),
    ctx.store.hiddenCourses(friendIds),
  ]);
  const current = classRows(courseRows);
  const selfCourseIds = new Set<string>();
  for (const r of current) if (r.userId === selfId && r.courseId !== null) selfCourseIds.add(r.courseId);
  for (const id of friendIds) out.set(id, sharedNow(id, current, selfCourseIds, hidden));
  return out;
}

/** For a signed-up caller who is not visible: per current class code, how
 *  many people `list` would show for it if they were. It runs `list`'s own
 *  relation and class rules on the caller as if visible, so a block, an
 *  unconfirmed pair, a hidden or suspended friend and a hidden class are not
 *  counted. Nothing but numbers leaves. Empty for anyone else. */
async function lockedCounts(ctx: FriendsContext, self: FriendProfile): Promise<Record<string, number>> {
  const counts: Record<string, number> = {};
  if (self.visible || self.suspendedAt !== null) return counts;
  const rel = await loadRelations(ctx.store, { ...self, visible: true });
  if (rel.friends.length === 0) return counts;
  const sharedBy = await sharedByFriend(ctx, self.userId, rel.friends.map((f) => f.userId));
  for (const shared of sharedBy.values()) {
    for (const code of new Set(shared.map((c) => c.code))) counts[code] = (counts[code] ?? 0) + 1;
  }
  return counts;
}

/** The empty answer for a caller who is not active, plus `locked` when they
 *  are signed up but switched off. */
async function emptyFor(ctx: FriendsContext, self: FriendProfile | null): Promise<ListShape> {
  const result = EMPTY_LIST();
  if (!self || self.suspendedAt !== null || self.visible) return result;
  const locked = await lockedCounts(ctx, self);
  if (Object.keys(locked).length > 0) result.locked = locked;
  return result;
}

const EMPTY_LIST = (): ListShape => ({ candidates: [], friends: [], boops: [] });

async function listFor(ctx: FriendsContext, self: FriendProfile): Promise<ListShape> {
  const rel = await loadRelations(ctx.store, self);
  if (rel.candidates.length === 0 && rel.friends.length === 0) return EMPTY_LIST();
  const result = EMPTY_LIST();
  result.candidates = rel.candidates.map(person);
  if (rel.friends.length === 0) return result;

  const friendIds = rel.friends.map((f) => f.userId);
  const [sharedBy, boopRows] = await Promise.all([
    sharedByFriend(ctx, self.userId, friendIds),
    ctx.store.boopsOf(self.userId),
  ]);

  result.friends = rel.friends.map((f) => ({
    id: f.userId,
    firstName: f.firstName ?? "",
    lastName: f.lastName ?? "",
    classYear: f.classYear,
    shared: sharedBy.get(f.userId) ?? [],
    boop: boopStateFor(boopRows, self.userId, f.userId),
  }));
  await attachAvatars(ctx.store, result.friends);
  const friendSet = new Set(friendIds);
  result.boops = boopRows
    .filter((r) => r.lastFrom !== self.userId && friendSet.has(r.lastFrom) && r.seenAt === null)
    .map((r) => ({ from: r.lastFrom, emoji: r.emoji, at: r.lastAt.toISOString() }))
    .sort((a, b) => (a.at < b.at ? -1 : a.at > b.at ? 1 : 0));
  return result;
}

/** `list`. */
export async function listFriends(ctx: FriendsContext, userId: string): Promise<ListShape> {
  const self = await ctx.store.getProfile(userId);
  const result = isActive(self) ? await listFor(ctx, self) : await emptyFor(ctx, self);
  if (self && self.suspendedAt === null && (await needsUpload(ctx.store, self))) result.nudge = true;
  return result;
}

/** Whether another active user's upload matched the caller after the caller's
 *  last upload, with no row back. A number that is not yet a user's is never
 *  stored, so without this the earlier joiner of a pair waits out its upload
 *  spacing before anything happens (the two-phone run). The wrong version
 *  ignores when the match was made: someone who has a number the caller does
 *  not have would then nudge forever, no upload could clear it (a third of
 *  students in the campus simulation), and the phone's "spent" rule would
 *  silence real newcomers too. Blocks in either direction are left out. */
async function needsUpload(store: FriendsStore, self: FriendProfile): Promise<boolean> {
  const userId = self.userId;
  const since = self.lastMatchAt?.getTime() ?? -Infinity;
  const inbound = (await store.unreciprocatedInbound(userId)).filter((r) => r.matchedAt.getTime() > since);
  if (inbound.length === 0) return false;
  const blocks = await store.blocks(userId);
  const hidden = new Set<string>([...blocks.blocked, ...blocks.blockedBy]);
  const open = inbound.map((r) => r.userId).filter((id) => !hidden.has(id));
  if (open.length === 0) return false;
  return (await store.getProfiles(open)).some(isActive);
}

// =============================================================================
// friends: settings and classes
// =============================================================================

export async function setSettings(
  ctx: FriendsContext,
  userId: string,
  input: Record<string, unknown>,
): Promise<{ visible: boolean; hiddenCourses: string[] }> {
  const hasVisible = input.visible !== undefined;
  const hasHidden = input.hiddenCourses !== undefined;
  if (hasVisible && typeof input.visible !== "boolean") throw bad("visible must be true or false");
  let hidden: string[] | null = null;
  if (hasHidden) {
    if (!Array.isArray(input.hiddenCourses)) throw bad("hiddenCourses must be a list");
    hidden = normalizedCodeList(input.hiddenCourses, HIDDEN_MAX);
  }
  const profile = await ctx.store.getProfile(userId);
  if (!profile) {
    if (hasVisible || hasHidden) throw new HttpError(409, "not_verified", "verify your Penn email first");
    return { visible: false, hiddenCourses: [] };
  }

  if (hasVisible && input.visible === true) {
    // Visible with no name or no number would be a profile nobody can match,
    // so the phone is told to finish setup first. A contested number counts
    // as a claim: the answer must not reveal that the number is taken.
    if (!profile.firstName || (!profile.phoneHmac && !profile.phoneClaimHmac)) {
      throw new HttpError(409, "not_ready", "add your name and phone number first");
    }
    await ctx.store.setVisible(userId, true);
  } else if (hasVisible) {
    await ctx.store.setVisible(userId, false);
    // Past classes are only ever stored for a visible user; leaving the list
    // stops people finding you, and the wrong version keeps the history.
    await ctx.store.replacePastCourses(userId, []);
  }
  if (hidden) await ctx.store.setHiddenCourses(userId, hidden);

  const after = await ctx.store.getProfile(userId);
  const stored = (await ctx.store.hiddenCourses([userId])).get(userId) ?? [];
  return { visible: after?.visible ?? false, hiddenCourses: stored };
}

export async function putPastCourses(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ stored: number }> {
  if (!Array.isArray(input.courses)) throw bad("courses must be a list");
  const profile = await ctx.store.getProfile(userId);
  if (!profile || !profile.visible) throw new HttpError(409, "not_visible", "turn on visibility first");
  const out: Array<{ code: string; term: string; section?: string }> = [];
  const seen = new Set<string>();
  for (const item of input.courses.slice(0, 500)) {
    if (!isRecord(item)) continue;
    const code = normalizeCourseCode(item.code);
    const term = normalizeTerm(item.term);
    if (!code || !term || seen.has(`${code}|${term}`)) continue;
    seen.add(`${code}|${term}`);
    // A section that is not 1 to 4 digits is dropped, not an error: the class
    // is still stored, it just cannot say which professor it had.
    const section = typeof item.section === "string" && PAST_SECTION.test(item.section) ? item.section : undefined;
    out.push(section === undefined ? { code, term } : { code, term, section });
    if (out.length >= PAST_MAX) break;
  }
  await ctx.store.replacePastCourses(userId, out);
  return { stored: out.length };
}

// =============================================================================
// friends: matching
// =============================================================================

/** `match`. The uploaded hashes are used once and dropped: only the rows for
 *  people who are themselves active users are written. The response is the
 *  caller's full state, so it is byte-identical whether the uploaded numbers
 *  belonged to nobody or to someone who has not uploaded the caller's. */
export async function matchContacts(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<ListShape> {
  if (!Array.isArray(input.hashes)) throw bad("hashes must be a list");
  if (input.hashes.length > MATCH_MAX_HASHES) throw bad(`at most ${MATCH_MAX_HASHES} hashes per call`);
  if (!(await ctx.store.rateCheck(`match:${userId}`, MATCH_CALLS_PER_HOUR, HOUR_SECONDS))) {
    throw new HttpError(429, "rate_limited", "too many uploads; try again later");
  }
  let self = await ctx.store.getProfile(userId);
  // A parked claim (another profile held the number when this one asked) is
  // tried again here, the one call every phone makes on open. If the holder
  // has left since, the claim succeeds and this profile starts matching
  // without the student doing anything. While the number is still held the
  // retry changes nothing, and the answer below is the same empty list.
  // It is retried whenever a claim is parked, also for a profile that holds
  // another number meanwhile (a contested claim keeps the current one).
  if (self && self.phoneClaimHmac) {
    if ((await ctx.store.claimPhone(userId, self.phoneClaimHmac, ctx.now)) === "held") {
      self = await ctx.store.getProfile(userId);
    }
  }
  if (!isActive(self)) {
    // Still an upload as far as the nudge goes, though nothing is matched.
    if (self) await ctx.store.setLastMatchAt(userId, ctx.now);
    return emptyFor(ctx, self);
  }

  const valid = new Set<string>();
  for (const h of input.hashes) {
    const v = validatePhoneHash(h);
    if (v) valid.add(v);
  }
  const sign = await makeHmac(ctx.pepper);
  const hmacs: string[] = [];
  // Which of the caller's own hashes each server key came from, kept for
  // this request only. It lets the answer say, for a candidate, WHICH
  // uploaded number matched, so the phone can compare the verified name with
  // that one contact card. Without it the phone can only ask "do I know
  // anyone called Maya", which lets a stranger who took a friend's number
  // pass as any Maya in the address book.
  const clientHashByHmac = new Map<string, string>();
  for (const h of valid) {
    const key = await sign(`phone:${h}`);
    hmacs.push(key);
    clientHashByHmac.set(key, h);
  }

  let matched = 0;
  const uploadedHashByUser = new Map<string, string>();
  if (hmacs.length > 0) {
    const [found, blocks] = await Promise.all([ctx.store.profilesByPhoneHmacs(hmacs), ctx.store.blocks(userId)]);
    const hidden = new Set<string>([...blocks.blocked, ...blocks.blockedBy]);
    const usable = found.filter((p) => p.userId !== userId && isActive(p) && !hidden.has(p.userId));
    for (const p of usable) {
      const h = p.phoneHmac ? clientHashByHmac.get(p.phoneHmac) : undefined;
      if (h) uploadedHashByUser.set(p.userId, h);
    }
    const ids = usable.map((p) => p.userId);
    matched = ids.length;
    if (ids.length > 0) await ctx.store.recordMatches(userId, ids, ctx.now);
  }
  // Only once the rows are written: a call that failed before this has not
  // answered anyone's match, so the nudge stays.
  await ctx.store.setLastMatchAt(userId, ctx.now);
  ctx.log?.(`friends: match hashes=${valid.size} matched=${matched}`);

  try {
    await ctx.store.sweep(ctx.now, new Date(ctx.now.getTime() - STALE_MATCH_MS));
  } catch {
    // Housekeeping must never fail an upload.
  }
  const result = await listFor(ctx, self);
  // Only candidates carry `hash`, and a candidate is already someone who
  // uploaded the caller's number too. A hash is never echoed for a number
  // that merely belongs to a user: that would be the enumeration this
  // function exists to prevent. A candidate from an earlier upload that is
  // not in this one has no `hash`; the phone leaves it undecided.
  for (const c of result.candidates) {
    const h = uploadedHashByUser.get(c.id);
    if (h) c.hash = h;
  }
  return result;
}

/** `confirm` and `reject`. Only for a current candidate or friend: any other
 *  id gets the same `{ok: true}` and nothing changes, so ids cannot be probed
 *  for who uses Smooth. */
export async function decideMatch(
  ctx: FriendsContext,
  userId: string,
  input: Record<string, unknown>,
  decision: "confirmed" | "rejected",
): Promise<{ ok: true }> {
  if (typeof input.userId !== "string") throw bad("userId is required");
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self)) return { ok: true };
  const rel = await loadRelations(ctx.store, self);
  const target = input.userId;
  if (rel.candidates.some((p) => p.userId === target) || rel.friends.some((p) => p.userId === target)) {
    // The one moment a pair becomes mutually confirmed: the caller was still
    // a candidate (not yet confirmed) and the other side had confirmed. Read
    // before writing; a repeat confirm finds the caller already a friend or
    // waiting, never a candidate, so the push goes at most once per pair.
    let joins = false;
    if (decision === "confirmed" && rel.candidates.some((p) => p.userId === target)) {
      const theirs = (await ctx.store.matchesTo(userId, [target])).find((r) => r.userId === target);
      joins = !!theirs && !!theirs.confirmedAt && !theirs.rejectedAt;
    }
    await ctx.store.setMatchDecision(userId, target, decision, ctx.now);
    if (joins && ctx.pushEnabled && ctx.push) {
      // Same rule as a boop: a push failure never fails the confirm.
      try {
        const tokens = await ctx.store.pushTokens(target);
        if (tokens.length > 0) {
          const answer = await ctx.push.send(tokens, `${self.firstName} is now your friend on smooth`, ctx.now.getTime(), "friend_joined");
          for (const token of answer.gone) await ctx.store.deletePushToken(token);
        }
      } catch {
        // Nothing here may name a token.
      }
    }
  }
  return { ok: true };
}

export async function friendsInCourse(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ friends: PersonShape[] }> {
  const courseId = typeof input.courseId === "string" && input.courseId.length > 0 ? input.courseId : null;
  const code = courseId === null ? normalizeCourseCode(input.code) : null;
  if (courseId === null && code === null) throw bad("courseId or a course code is required");
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self)) return { friends: [] };
  const rel = await loadRelations(ctx.store, self);
  if (rel.friends.length === 0) return { friends: [] };
  const ids = rel.friends.map((f) => f.userId);
  const [rows, hidden] = await Promise.all([
    ctx.store.currentCourses(ids, currentSince(ctx.now)),
    ctx.store.hiddenCourses(ids),
  ]);
  const inCourse = new Set<string>();
  for (const r of classRows(rows)) {
    const same = courseId !== null ? r.courseId === courseId : r.code === code;
    if (same && !hides(hidden, r.userId, r.code)) inCourse.add(r.userId);
  }
  const people = rel.friends.filter((f) => inCourse.has(f.userId)).map(person);
  await attachAvatars(ctx.store, people);
  return { friends: people };
}

export interface TookEntry {
  code: string;
  /** `sameProfessor` is present (and true) only for someone who took the
   *  class with a lecture instructor the caller has now. Never false. */
  took: Array<PersonShape & { term: string | null; sameProfessor?: true }>;
  taking: PersonShape[];
}

/** One past class to compare with the caller's current professor. */
interface ProfessorFact {
  /** Identifies the row in the answer; opaque to the resolver. */
  key: string;
  code: string;
  term: string | null;
  section?: string;
}

/** The `key`s of the facts whose lecture instructors include one of the
 *  caller's current lecture instructors for the same course code. Every
 *  doubt (no `professors` option, the caller is not in the class now, no
 *  section where the sections differ, a failed or late Penn Labs answer) is
 *  simply a key left out: the caller must not be able to tell a different
 *  professor from an unknown one. Never throws. */
async function sameProfessorKeys(ctx: FriendsContext, callerRows: ClassRow[], facts: ProfessorFact[]): Promise<Set<string>> {
  const out = new Set<string>();
  if (!ctx.professors || facts.length === 0) return out;
  try {
    const currentSemester = academicSemester(ctx.now);
    const callerSections = new Map<string, Array<string | undefined>>();
    for (const r of callerRows) callerSections.set(r.code, [...(callerSections.get(r.code) ?? []), r.section]);

    // The caller's current classes first, so a spent fetch budget never
    // leaves the one thing every answer needs unknown.
    const wants: ProfessorWant[] = [];
    const candidates = facts.filter((f) => callerSections.has(f.code) && termToSemester(f.term) !== null);
    if (candidates.length === 0) return out;
    for (const code of new Set(candidates.map((f) => f.code))) wants.push({ code, semester: currentSemester });
    for (const f of candidates) wants.push({ code: f.code, semester: termToSemester(f.term)! });

    const resolver = new ProfessorResolver(ctx.store, ctx.professors, ctx.now, ctx.log);
    await resolver.load(wants);

    const callerSets = new Map<string, string[]>();
    for (const [code, sections] of callerSections) {
      const map = resolver.lectures(code, currentSemester);
      const union = new Set<string>();
      for (const section of sections) for (const k of instructorsFor(map, section) ?? []) union.add(k);
      if (union.size > 0) callerSets.set(code, [...union]);
    }
    for (const f of candidates) {
      const callerSet = callerSets.get(f.code);
      if (!callerSet) continue;
      const theirs = instructorsFor(resolver.lectures(f.code, termToSemester(f.term)!), f.section);
      if (sharesInstructor(callerSet, theirs)) out.add(f.key);
    }
  } catch {
    // Unknown, never an error in a friends answer.
  }
  return out;
}

export async function tookCourses(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ courses: TookEntry[] }> {
  if (!Array.isArray(input.codes)) throw bad("codes must be a list");
  if (input.codes.length > TOOK_MAX_CODES) throw bad(`at most ${TOOK_MAX_CODES} codes per call`);
  const codes = normalizedCodeList(input.codes, TOOK_MAX_CODES);
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self) || codes.length === 0) return { courses: [] };
  const rel = await loadRelations(ctx.store, self);
  if (rel.friends.length === 0) return { courses: [] };
  const ids = rel.friends.map((f) => f.userId);
  // The caller's own current classes ride along for the professor
  // comparison; the `taking` list below only ever reads friends' rows.
  const [past, current, hidden] = await Promise.all([
    ctx.store.pastCourses(ids, codes),
    ctx.store.currentCourses(ctx.professors ? [userId, ...ids] : ids, currentSince(ctx.now)),
    ctx.store.hiddenCourses(ids),
  ]);
  const byId = new Map(rel.friends.map((f) => [f.userId, f]));
  const out: TookEntry[] = [];
  const facts: ProfessorFact[] = [];
  const items = new Map<string, TookEntry["took"][number]>();
  for (const code of codes) {
    const took: TookEntry["took"] = [];
    const seenTook = new Set<string>();
    for (const r of past) {
      const p = byId.get(r.userId);
      if (!p || normalizeCourseCode(r.code) !== code || hides(hidden, r.userId, code)) continue;
      const key = `${r.userId}|${r.term}`;
      if (seenTook.has(key)) continue;
      seenTook.add(key);
      const item: TookEntry["took"][number] = { ...person(p), term: r.term };
      took.push(item);
      const factKey = `${code}|${key}`;
      items.set(factKey, item);
      facts.push({ key: factKey, code, term: r.term, ...(r.section ? { section: r.section } : {}) });
    }
    const taking: PersonShape[] = [];
    const seenTaking = new Set<string>();
    for (const r of classRows(current)) {
      const p = byId.get(r.userId);
      if (!p || r.code !== code || hides(hidden, r.userId, code) || seenTaking.has(r.userId)) continue;
      seenTaking.add(r.userId);
      taking.push(person(p));
    }
    if (took.length === 0 && taking.length === 0) continue;
    took.sort((a, b) => (a.id + a.term < b.id + b.term ? -1 : 1));
    taking.sort((a, b) => (a.id < b.id ? -1 : 1));
    out.push({ code, took, taking });
  }
  const callerRows = classRows(current).filter((r) => r.userId === userId);
  const same = await sameProfessorKeys(ctx, callerRows, facts);
  for (const key of same) {
    const item = items.get(key);
    if (item) item.sameProfessor = true;
  }
  // Array.prototype.sort is stable: people with the flag first, the rest in
  // the order they already had.
  if (same.size > 0) for (const entry of out) entry.took.sort((a, b) => Number(b.sameProfessor === true) - Number(a.sameProfessor === true));
  return { courses: out };
}

export interface FriendDetail extends PersonShape {
  classYear: number | null;
  sharedNow: SharedShape[];
  tookYours: Array<{ code: string; term: string | null; sameProfessor?: true }>;
  bothTook: Array<{ code: string; term: string | null }>;
  boop: BoopState;
}

export async function friendDetail(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<FriendDetail> {
  if (typeof input.userId !== "string") throw bad("userId is required");
  const notFound = () => new HttpError(404, "not_found", "not found");
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self)) throw notFound();
  const rel = await loadRelations(ctx.store, self);
  const friend = rel.friends.find((f) => f.userId === input.userId);
  if (!friend) throw notFound();

  const [courseRows, hidden, friendPast, selfPast, boopRows] = await Promise.all([
    ctx.store.currentCourses([userId, friend.userId], currentSince(ctx.now)),
    ctx.store.hiddenCourses([friend.userId]),
    ctx.store.pastCourses([friend.userId]),
    ctx.store.pastCourses([userId]),
    ctx.store.boopsOf(userId),
  ]);
  const current = classRows(courseRows);
  const selfCourseIds = new Set<string>();
  const selfCodes = new Set<string>();
  for (const r of current) {
    if (r.userId !== userId) continue;
    selfCodes.add(r.code);
    if (r.courseId !== null) selfCourseIds.add(r.courseId);
  }
  const selfPastCodes = new Set<string>();
  for (const r of selfPast) {
    const c = normalizeCourseCode(r.code);
    if (c) selfPastCodes.add(c);
  }
  const tookYours: FriendDetail["tookYours"] = [];
  const bothTook: FriendDetail["bothTook"] = [];
  const seen = new Set<string>();
  const facts: ProfessorFact[] = [];
  for (const r of friendPast) {
    const code = normalizeCourseCode(r.code);
    if (!code || hides(hidden, friend.userId, code)) continue;
    const key = `${code}|${r.term}`;
    if (seen.has(key)) continue;
    seen.add(key);
    if (selfCodes.has(code)) {
      tookYours.push({ code, term: r.term });
      facts.push({ key, code, term: r.term, ...(r.section ? { section: r.section } : {}) });
    }
    if (selfPastCodes.has(code)) bothTook.push({ code, term: r.term });
  }
  const same = await sameProfessorKeys(ctx, current.filter((r) => r.userId === userId), facts);
  for (const row of tookYours) {
    if (same.has(`${row.code}|${row.term}`)) row.sameProfessor = true;
  }
  const order = (a: { code: string; term: string | null }, b: { code: string; term: string | null }) =>
    `${a.code}|${a.term}` < `${b.code}|${b.term}` ? -1 : 1;
  tookYours.sort(order);
  if (same.size > 0) tookYours.sort((a, b) => Number(b.sameProfessor === true) - Number(a.sameProfessor === true));
  bothTook.sort(order);
  return {
    id: friend.userId,
    firstName: friend.firstName ?? "",
    lastName: friend.lastName ?? "",
    classYear: friend.classYear,
    sharedNow: sharedNow(friend.userId, current, selfCourseIds, hidden),
    tookYours,
    bothTook,
    boop: boopStateFor(boopRows, userId, friend.userId),
  };
}

// =============================================================================
// friends: boops
// =============================================================================

export async function sendBoopTo(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ sent: true }> {
  if (typeof input.userId !== "string") throw bad("userId is required");
  // Exact comparison against the list: a variation selector or a lookalike
  // is a different string and is refused.
  if (typeof input.emoji !== "string" || !BOOP_EMOJI.includes(input.emoji)) throw bad("that emoji is not allowed");
  const emoji = input.emoji;
  const notFound = () => new HttpError(404, "not_found", "not found");
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self)) throw notFound();
  const rel = await loadRelations(ctx.store, self);
  const target = rel.friends.find((f) => f.userId === input.userId);
  if (!target) throw notFound();

  if (!(await ctx.store.rateCheck(`boop:${userId}`, BOOP_DAILY_CAP, DAY_SECONDS))) {
    throw new HttpError(429, "boop_cap", "that's enough boops for today");
  }
  if (!(await ctx.store.sendBoop(userId, target.userId, emoji, ctx.now))) {
    throw new HttpError(409, "waiting", "wait for them to boop back");
  }
  if (ctx.pushEnabled && ctx.push) {
    // A push failure never fails the boop: the row is stored and the
    // receiver sees it the next time the app opens.
    try {
      const tokens = await ctx.store.pushTokens(target.userId);
      if (tokens.length > 0) {
        const answer = await ctx.push.send(tokens, `${self.firstName} booped you ${emoji}`, ctx.now.getTime());
        for (const token of answer.gone) await ctx.store.deletePushToken(token);
      }
    } catch {
      // Logged by count at the handler; nothing here may name a token.
    }
  }
  return { sent: true };
}

export async function boopsSeen(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ ok: true }> {
  if (!Array.isArray(input.userIds)) throw bad("userIds must be a list");
  const ids = input.userIds.filter((v): v is string => typeof v === "string").slice(0, SEEN_MAX_IDS);
  if (ids.length > 0) await ctx.store.markBoopsSeen(userId, ids, ctx.now);
  return { ok: true };
}

// =============================================================================
// friends: blocks and reports
// =============================================================================

/** Whether a match row exists between the two in EITHER direction. A person
 *  the caller rejected or un-friended is no longer a candidate or a friend
 *  but must stay blockable and reportable: the rows survive a reject. An id
 *  with no row at all is a stranger, and the callers answer it exactly like
 *  a known one, so ids cannot be probed. */
async function hasMatchWith(store: FriendsStore, userId: string, target: string): Promise<boolean> {
  if ((await store.matchesFrom(userId)).some((r) => r.otherId === target)) return true;
  return (await store.matchesTo(userId, [target])).length > 0;
}

async function blockBoth(store: FriendsStore, a: string, b: string, now: Date): Promise<void> {
  await store.addBlock(a, b, now);
  await store.deleteMatchesBetween(a, b);
  await store.deleteBoopsBetween(a, b);
}

export async function blockUser(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ ok: true }> {
  if (typeof input.userId !== "string") throw bad("userId is required");
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self)) return { ok: true };
  const target = input.userId;
  if (target !== userId && (await hasMatchWith(ctx.store, userId, target))) {
    await blockBoth(ctx.store, userId, target, ctx.now);
  }
  return { ok: true };
}

export async function unblockUser(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ ok: true }> {
  if (typeof input.userId !== "string") throw bad("userId is required");
  await ctx.store.removeBlock(userId, input.userId);
  return { ok: true };
}

export async function listBlocked(ctx: FriendsContext, userId: string): Promise<{ blocked: PersonShape[] }> {
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self)) return { blocked: [] };
  const { blocked } = await ctx.store.blocks(userId);
  if (blocked.length === 0) return { blocked: [] };
  const profiles = (await ctx.store.getProfiles(blocked)).sort(byName);
  return { blocked: profiles.map(person) };
}

export async function reportUser(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ ok: true }> {
  if (typeof input.userId !== "string") throw bad("userId is required");
  if (typeof input.reason !== "string" || !REPORT_REASONS.includes(input.reason)) throw bad("reason is not valid");
  let note: string | null = null;
  if (input.note !== undefined && input.note !== null) {
    if (typeof input.note !== "string") throw bad("note must be text");
    const trimmed = input.note.trim();
    if ([...trimmed].length > 500) throw bad("note is longer than 500 characters");
    note = trimmed.length > 0 ? trimmed : null;
  }
  const self = await ctx.store.getProfile(userId);
  if (!isActive(self)) return { ok: true };
  if (!(await ctx.store.rateCheck(`report:${userId}`, REPORTS_PER_DAY, DAY_SECONDS))) {
    throw new HttpError(429, "rate_limited", "too many reports today");
  }
  const target = input.userId;
  const known = target !== userId &&
    ((await hasMatchWith(ctx.store, userId, target)) || (await ctx.store.blocks(userId)).blocked.includes(target));
  if (!known) return { ok: true };

  await ctx.store.addReport({ reporterId: userId, reportedId: target, reason: input.reason as ReportReason, note, createdAt: ctx.now });
  await blockBoth(ctx.store, userId, target, ctx.now);
  // Three different people in a week take a profile out of every result
  // until an operator looks. The wrong version counts reports, which lets
  // one person suspend anyone by reporting ten times.
  const reporters = await ctx.store.distinctReporters(target, new Date(ctx.now.getTime() - AUTO_HOLD_WINDOW_MS));
  if (reporters >= AUTO_HOLD_REPORTERS) await ctx.store.setSuspended(target, ctx.now);
  return { ok: true };
}

// =============================================================================
// friends: profile pictures
// =============================================================================

function invalidImage(): HttpError {
  return new HttpError(400, "invalid_image", "that picture can't be used");
}

/** Strict base64 to bytes, or null. The pattern is checked first so `atob`
 *  never sees whitespace or URL-safe characters it would be lenient about. */
function decodeStrictBase64(raw: string): Uint8Array | null {
  if (raw.length === 0 || raw.length > AVATAR_MAX_BASE64 || !BASE64.test(raw)) return null;
  try {
    const binary = atob(raw);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return bytes;
  } catch {
    return null;
  }
}

function encodeBase64(bytes: Uint8Array): string {
  let binary = "";
  // In slices: spreading 64 KB into one call overflows the argument limit.
  for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(binary);
}

/** `avatar_set`. The picture is the student's own, optional, and shown only
 *  to friends who can already see them. The server checks what it can
 *  without decoding the image: valid base64, 4 to 65,536 bytes, and the
 *  three-byte JPEG signature. It does not re-encode, so a file that starts
 *  like a JPEG but is not one is stored; the phone resizes and strips
 *  location data before sending, and the server only bounds the damage
 *  (a size cap, a daily limit, report and suspension). */
export async function putAvatar(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ ok: true; avatar: number }> {
  const bytes = typeof input.jpeg === "string" ? decodeStrictBase64(input.jpeg) : null;
  if (!bytes || bytes.length < AVATAR_MIN_BYTES || bytes.length > AVATAR_MAX_BYTES) throw invalidImage();
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8 || bytes[2] !== 0xff) throw invalidImage();
  const profile = await ctx.store.getProfile(userId);
  if (!profile) throw new HttpError(409, "not_verified", "verify your Penn email first");
  if (!(await ctx.store.rateCheck(`avatar:${userId}`, AVATAR_SETS_PER_DAY, DAY_SECONDS))) {
    throw new HttpError(429, "rate_limited", "too many picture changes today");
  }
  const avatar = await ctx.store.setAvatar(userId, bytes, ctx.now);
  return { ok: true, avatar };
}

export async function removeAvatar(ctx: FriendsContext, userId: string): Promise<{ ok: true }> {
  await ctx.store.deleteAvatar(userId);
  return { ok: true };
}

/** `avatar`. The caller's own picture, or the picture of someone who would
 *  appear in the caller's `friends` list right now (`loadRelations`, the
 *  rule `list` uses: both confirmed, both active, not suspended, no block).
 *  Every other case, a person with no picture included, is the same
 *  `{ jpeg: null }` 200, so the answer never says whether an id exists, is
 *  a candidate, is blocked or has hidden themselves. The wrong version is a
 *  404 for the strangers, which is an id oracle. */
export async function fetchAvatar(
  ctx: FriendsContext,
  userId: string,
  input: Record<string, unknown>,
): Promise<{ jpeg: string; avatar: number } | { jpeg: null }> {
  if (typeof input.id !== "string") throw bad("id is required");
  const none = { jpeg: null } as const;
  const target = input.id;
  const self = await ctx.store.getProfile(userId);
  if (!self) return none;
  if (target !== userId) {
    if (!isActive(self)) return none;
    const rel = await loadRelations(ctx.store, self);
    if (!rel.friends.some((f) => f.userId === target)) return none;
  }
  const row = await ctx.store.avatar(target);
  if (!row) return none;
  return { jpeg: encodeBase64(row.jpeg), avatar: row.version };
}

// =============================================================================
// friends: push tokens
// =============================================================================

export async function putPushToken(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ ok: true }> {
  if (typeof input.token !== "string" || !PUSH_TOKEN.test(input.token)) throw bad("token is not valid");
  if (input.environment !== "production" && input.environment !== "development") throw bad("environment is not valid");
  const profile = await ctx.store.getProfile(userId);
  if (!profile) throw new HttpError(409, "not_verified", "verify your Penn email first");
  await ctx.store.putPushToken({ token: input.token, userId, environment: input.environment }, ctx.now);
  return { ok: true };
}

export async function deletePushTokenFor(ctx: FriendsContext, userId: string, input: Record<string, unknown>): Promise<{ ok: true }> {
  if (typeof input.token !== "string") throw bad("token is not valid");
  // Only the owner may delete a token: a token is a secret, but a caller
  // who learned one must still not be able to switch off someone's pushes.
  const mine = await ctx.store.pushTokens(userId);
  if (mine.some((t) => t.token === input.token)) await ctx.store.deletePushToken(input.token);
  return { ok: true };
}
