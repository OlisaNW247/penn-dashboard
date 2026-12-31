// The deployed implementation of `FriendsStore` (friendsStore.ts) over
// PostgREST with the service-role client. The rules of the feature live in
// friends.ts; this file only reads and writes rows. The four operations that
// must be atomic (`rateCheck`, `bumpCodeAttempts`, `claimPhone`, `sendBoop`)
// and the sweep are SQL functions in migration 20261219090000_friends.sql,
// called with `rpc`, because each must act on the row as it is now: a read
// followed by a write would let two racing requests both pass a limit, both
// hold one phone number or both take one boop turn.
//
// Three rules for every query here:
//   - A list in `.in(...)` is cut into chunks of at most 200 values (40 for
//     phone hashes, which are 64 characters each). The list travels in the
//     URL, and a thousand uuids would overflow it. An empty list makes NO
//     request and answers the empty result.
//   - PostgREST answers at most 1000 rows per request. Reads that can grow
//     past that (past classes, enrollments, match rows, blocks, boops) are paged with
//     `range`, ordered by a stable key, until a page comes back short. The
//     wrong version is a single read that silently drops everyone after the
//     thousandth row.
//   - Every error is thrown. A swallowed error here would read as "no
//     friends" or "not rate limited", which fails open on a privacy rule.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2.115.0";
import {
  boopPair,
  type BoopRow,
  type CourseRow,
  type FriendProfile,
  type FriendsStore,
  type InstructorCacheRow,
  type MatchRow,
  type PendingCode,
  type PushTokenRow,
  type ReportRow,
} from "./friendsStore.ts";

export const IN_CHUNK = 200;
/** Phone hashes are 64 hex characters each, so 200 of them make a URL of
 *  about 13 KB, past what the gateway accepts; 40 stay under 3 KB. */
export const PHONE_IN_CHUNK = 40;
const PAGE = 1000;

function chunk<T>(list: T[], size = IN_CHUNK): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < list.length; i += size) out.push(list.slice(i, i + size));
  return out;
}

function unique<T>(list: T[]): T[] {
  return [...new Set(list)];
}

/** PostgREST sends and reads a bytea column as a `\\x` hex string. */
export function bytesToPgHex(bytes: Uint8Array): string {
  let out = "\\x";
  for (const b of bytes) out += b.toString(16).padStart(2, "0");
  return out;
}

export function pgHexToBytes(value: unknown): Uint8Array {
  if (typeof value !== "string" || !/^\\x(?:[0-9a-fA-F]{2})*$/.test(value)) throw new Error("bytea column was not a hex string");
  const hex = value.slice(2);
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

/** A picture's version: whole epoch seconds of `updated_at`. */
function versionOf(updatedAt: unknown): number {
  return Math.floor(new Date(updatedAt as string).getTime() / 1000);
}

function date(v: unknown): Date | null {
  return typeof v === "string" && v.length > 0 ? new Date(v) : null;
}

type Row = Record<string, unknown>;

function profileFromRow(r: Row): FriendProfile {
  return {
    userId: r.user_id as string,
    email: r.email as string,
    emailKey: r.email_key as string,
    verifiedAt: new Date(r.verified_at as string),
    firstName: (r.first_name as string | null) ?? null,
    lastName: (r.last_name as string | null) ?? null,
    nameSource: (r.name_source as "canvas" | null) ?? null,
    nameSetAt: date(r.name_set_at),
    phoneHmac: (r.phone_hmac as string | null) ?? null,
    phoneClaimHmac: (r.phone_claim_hmac as string | null) ?? null,
    visible: r.visible === true,
    classYear: typeof r.class_year === "number" ? r.class_year : null,
    suspendedAt: date(r.suspended_at),
    lastMatchAt: date(r.last_match_at),
  };
}

function matchFromRow(r: Row): MatchRow {
  return {
    userId: r.user_id as string,
    otherId: r.other_id as string,
    matchedAt: new Date(r.matched_at as string),
    lastSeenAt: new Date(r.last_seen_at as string),
    confirmedAt: date(r.confirmed_at),
    rejectedAt: date(r.rejected_at),
  };
}

function boopFromRow(r: Row): BoopRow {
  return {
    userLo: r.user_lo as string,
    userHi: r.user_hi as string,
    lastFrom: r.last_from as string,
    emoji: r.emoji as string,
    lastAt: new Date(r.last_at as string),
    seenAt: date(r.seen_at),
  };
}

export class PostgrestFriendsStore implements FriendsStore {
  constructor(private readonly client: SupabaseClient) {}

  /** Pages a read until a page is short. `build` makes one page's query. */
  // deno-lint-ignore no-explicit-any
  private async pages(build: (from: number, to: number) => any): Promise<Row[]> {
    const all: Row[] = [];
    for (let from = 0;; from += PAGE) {
      const { data, error } = await build(from, from + PAGE - 1);
      if (error) throw error;
      const rows = (data ?? []) as Row[];
      all.push(...rows);
      if (rows.length < PAGE) return all;
    }
  }

  // --- limits -----------------------------------------------------------

  async rateCheck(key: string, limit: number, windowSeconds: number): Promise<boolean> {
    const { data, error } = await this.client.rpc("friend_rate_check", {
      p_key: key,
      p_limit: limit,
      p_window_seconds: windowSeconds,
    });
    if (error) throw error;
    return data === true;
  }

  // --- email codes ------------------------------------------------------

  async putCode(row: PendingCode): Promise<void> {
    const { error } = await this.client.from("friend_email_codes").upsert({
      user_id: row.userId,
      email: row.email,
      code_hmac: row.codeHmac,
      expires_at: row.expiresAt.toISOString(),
      attempts: row.attempts,
    }, { onConflict: "user_id" });
    if (error) throw error;
  }

  async getCode(userId: string): Promise<PendingCode | null> {
    const { data, error } = await this.client.from("friend_email_codes").select("*").eq("user_id", userId).maybeSingle();
    if (error) throw error;
    if (!data) return null;
    const r = data as Row;
    return {
      userId: r.user_id as string,
      email: r.email as string,
      codeHmac: r.code_hmac as string,
      expiresAt: new Date(r.expires_at as string),
      attempts: Number(r.attempts ?? 0),
    };
  }

  async bumpCodeAttempts(userId: string): Promise<number> {
    const { data, error } = await this.client.rpc("friend_bump_code_attempts", { p_user: userId });
    if (error) throw error;
    return Number(data ?? 0);
  }

  async deleteCode(userId: string): Promise<void> {
    const { error } = await this.client.from("friend_email_codes").delete().eq("user_id", userId);
    if (error) throw error;
  }

  // --- profiles ---------------------------------------------------------

  async getProfile(userId: string): Promise<FriendProfile | null> {
    const { data, error } = await this.client.from("friend_profiles").select("*").eq("user_id", userId).maybeSingle();
    if (error) throw error;
    return data ? profileFromRow(data as Row) : null;
  }

  async getProfiles(userIds: string[]): Promise<FriendProfile[]> {
    const out: FriendProfile[] = [];
    for (const ids of chunk(unique(userIds))) {
      const { data, error } = await this.client.from("friend_profiles").select("*").in("user_id", ids);
      if (error) throw error;
      for (const r of (data ?? []) as Row[]) out.push(profileFromRow(r));
    }
    return out;
  }

  async profileByEmailKey(emailKey: string): Promise<FriendProfile | null> {
    const { data, error } = await this.client.from("friend_profiles").select("*").eq("email_key", emailKey).maybeSingle();
    if (error) throw error;
    return data ? profileFromRow(data as Row) : null;
  }

  async createProfile(userId: string, email: string, emailKey: string, now: Date): Promise<void> {
    const { error } = await this.client.from("friend_profiles").insert({
      user_id: userId,
      email,
      email_key: emailKey,
      verified_at: now.toISOString(),
    });
    if (error) throw error;
  }

  async deleteProfile(userId: string): Promise<void> {
    const { error } = await this.client.from("friend_profiles").delete().eq("user_id", userId);
    if (error) throw error;
  }

  async setName(userId: string, firstName: string, lastName: string, now: Date): Promise<void> {
    const { error } = await this.client.from("friend_profiles").update({
      first_name: firstName,
      last_name: lastName,
      name_source: "canvas",
      name_set_at: now.toISOString(),
    }).eq("user_id", userId);
    if (error) throw error;
  }

  async claimPhone(userId: string, phoneHmac: string, _now: Date): Promise<"held" | "contested"> {
    const { data, error } = await this.client.rpc("friend_claim_phone", { p_user: userId, p_hmac: phoneHmac });
    if (error) throw error;
    return data === "held" ? "held" : "contested";
  }

  async setVisible(userId: string, visible: boolean): Promise<void> {
    const { error } = await this.client.from("friend_profiles").update({ visible }).eq("user_id", userId);
    if (error) throw error;
  }

  async setClassYear(userId: string, classYear: number | null): Promise<void> {
    const { error } = await this.client.from("friend_profiles").update({ class_year: classYear }).eq("user_id", userId);
    if (error) throw error;
  }

  async setSuspended(userId: string, at: Date | null): Promise<void> {
    const { error } = await this.client.from("friend_profiles").update({ suspended_at: at ? at.toISOString() : null }).eq("user_id", userId);
    if (error) throw error;
  }

  async setLastMatchAt(userId: string, now: Date): Promise<void> {
    const { error } = await this.client.from("friend_profiles").update({ last_match_at: now.toISOString() }).eq("user_id", userId);
    if (error) throw error;
  }

  async profilesByPhoneHmacs(hmacs: string[]): Promise<FriendProfile[]> {
    const out: FriendProfile[] = [];
    for (const list of chunk(unique(hmacs), PHONE_IN_CHUNK)) {
      const { data, error } = await this.client.from("friend_profiles").select("*").in("phone_hmac", list);
      if (error) throw error;
      for (const r of (data ?? []) as Row[]) out.push(profileFromRow(r));
    }
    return out;
  }

  // --- classes ----------------------------------------------------------

  async setHiddenCourses(userId: string, codes: string[]): Promise<void> {
    const del = await this.client.from("friend_hidden_courses").delete().eq("user_id", userId);
    if (del.error) throw del.error;
    const rows = unique(codes).map((code) => ({ user_id: userId, code }));
    if (rows.length === 0) return;
    const { error } = await this.client.from("friend_hidden_courses").upsert(rows, { onConflict: "user_id,code", ignoreDuplicates: true });
    if (error) throw error;
  }

  async hiddenCourses(userIds: string[]): Promise<Map<string, string[]>> {
    const out = new Map<string, string[]>();
    for (const ids of chunk(unique(userIds))) {
      const rows = await this.pages((from, to) =>
        this.client.from("friend_hidden_courses").select("user_id, code").in("user_id", ids).order("user_id").order("code").range(from, to)
      );
      for (const r of rows) {
        const id = r.user_id as string;
        const list = out.get(id) ?? [];
        list.push(r.code as string);
        out.set(id, list);
      }
    }
    return out;
  }

  async replacePastCourses(userId: string, courses: Array<{ code: string; term: string; section?: string }>): Promise<void> {
    const del = await this.client.from("friend_past_courses").delete().eq("user_id", userId);
    if (del.error) throw del.error;
    const seen = new Set<string>();
    const rows: Array<{ user_id: string; code: string; term: string; section: string | null }> = [];
    for (const c of courses) {
      const k = `${c.code}|${c.term}`;
      if (seen.has(k)) continue;
      seen.add(k);
      rows.push({ user_id: userId, code: c.code, term: c.term, section: c.section ?? null });
    }
    if (rows.length === 0) return;
    const { error } = await this.client.from("friend_past_courses").upsert(rows, { onConflict: "user_id,code,term", ignoreDuplicates: true });
    if (error) throw error;
  }

  async pastCourses(userIds: string[], codes?: string[]): Promise<CourseRow[]> {
    if (codes !== undefined && codes.length === 0) return [];
    const codeChunks: Array<string[] | null> = codes === undefined ? [null] : chunk(unique(codes));
    const out: CourseRow[] = [];
    for (const ids of chunk(unique(userIds))) {
      for (const cs of codeChunks) {
        const rows = await this.pages((from, to) => {
          let q = this.client.from("friend_past_courses").select("user_id, code, term, section").in("user_id", ids);
          if (cs) q = q.in("code", cs);
          return q.order("user_id").order("code").order("term").range(from, to);
        });
        for (const r of rows) {
          out.push({
            userId: r.user_id as string,
            courseId: null,
            code: r.code as string,
            name: null,
            term: (r.term as string | null) ?? null,
            ...(typeof r.section === "string" ? { section: r.section } : {}),
          });
        }
      }
    }
    return out;
  }

  async currentCourses(userIds: string[], since: Date): Promise<CourseRow[]> {
    const enrolled: Array<{ userId: string; courseId: string }> = [];
    for (const ids of chunk(unique(userIds))) {
      const rows = await this.pages((from, to) =>
        this.client.from("enrollments").select("user_id, course_id, last_seen_at").in("user_id", ids).gte("last_seen_at", since.toISOString())
          .order("user_id").order("course_id").range(from, to)
      );
      for (const r of rows) enrolled.push({ userId: r.user_id as string, courseId: String(r.course_id) });
    }
    if (enrolled.length === 0) return [];

    const info = new Map<string, { code: string; name: string | null; term: string | null; section?: string }>();
    for (const ids of chunk(unique(enrolled.map((e) => e.courseId)))) {
      const rows = await this.pages((from, to) =>
        this.client.from("courses").select("course_id, code, name, term, section").in("course_id", ids).order("course_id").range(from, to)
      );
      for (const r of rows) {
        info.set(String(r.course_id), {
          code: r.code as string,
          name: (r.name as string | null) ?? null,
          term: (r.term as string | null) ?? null,
          ...(typeof r.section === "string" ? { section: r.section } : {}),
        });
      }
    }

    const out: CourseRow[] = [];
    for (const e of enrolled) {
      const c = info.get(e.courseId);
      if (!c) continue;
      out.push({
        userId: e.userId,
        courseId: e.courseId,
        code: c.code,
        name: c.name,
        term: c.term,
        ...(c.section !== undefined ? { section: c.section } : {}),
      });
    }
    return out;
  }

  // --- instructor cache -------------------------------------------------

  async instructorCache(pairs: Array<{ code: string; semester: string }>): Promise<InstructorCacheRow[]> {
    if (pairs.length === 0) return [];
    const wanted = new Set(pairs.map((p) => `${p.code}|${p.semester}`));
    const out: InstructorCacheRow[] = [];
    for (const codes of chunk(unique(pairs.map((p) => p.code)))) {
      const rows = await this.pages((from, to) =>
        this.client.from("friend_course_instructors").select("code, semester, lecture, fetched_at").in("code", codes)
          .order("code").order("semester").range(from, to)
      );
      for (const r of rows) {
        const code = r.code as string;
        const semester = r.semester as string;
        if (!wanted.has(`${code}|${semester}`)) continue;
        const lecture = r.lecture;
        if (typeof lecture !== "object" || lecture === null || Array.isArray(lecture)) continue;
        out.push({ code, semester, lecture: lecture as Record<string, string[]>, fetchedAt: new Date(r.fetched_at as string) });
      }
    }
    return out;
  }

  async putInstructorCache(row: InstructorCacheRow): Promise<void> {
    const { error } = await this.client.from("friend_course_instructors").upsert(
      { code: row.code, semester: row.semester, lecture: row.lecture, fetched_at: row.fetchedAt.toISOString() },
      { onConflict: "code,semester" },
    );
    if (error) throw error;
  }

  // --- matches ----------------------------------------------------------

  async recordMatches(userId: string, otherIds: string[], now: Date): Promise<void> {
    const wanted = unique(otherIds);
    if (wanted.length === 0) return;
    const stamp = now.toISOString();

    // Which rows already exist. An existing row keeps its decision, so it is
    // only touched with an update of `last_seen_at`; an upsert of the whole
    // row would reset `confirmed_at` and `rejected_at` to null, which would
    // quietly end a friendship on the next contact upload.
    const existing = new Set<string>();
    for (const ids of chunk(wanted)) {
      const { data, error } = await this.client.from("friend_matches").select("other_id").eq("user_id", userId).in("other_id", ids);
      if (error) throw error;
      for (const r of (data ?? []) as Row[]) existing.add(r.other_id as string);
    }

    const fresh = wanted.filter((id) => !existing.has(id));
    for (const ids of chunk(fresh)) {
      // ignoreDuplicates: a racing upload that inserted the same row between
      // the select and here is left alone rather than overwritten.
      const rows = ids.map((id) => ({ user_id: userId, other_id: id, matched_at: stamp, last_seen_at: stamp }));
      const { error } = await this.client.from("friend_matches").upsert(rows, { onConflict: "user_id,other_id", ignoreDuplicates: true });
      if (error) throw error;
    }

    for (const ids of chunk([...existing])) {
      const { error } = await this.client.from("friend_matches").update({ last_seen_at: stamp }).eq("user_id", userId).in("other_id", ids);
      if (error) throw error;
    }
  }

  async matchesFrom(userId: string): Promise<MatchRow[]> {
    const rows = await this.pages((from, to) =>
      this.client.from("friend_matches").select("*").eq("user_id", userId).order("other_id").range(from, to)
    );
    return rows.map(matchFromRow);
  }

  async matchesTo(userId: string, fromIds: string[]): Promise<MatchRow[]> {
    const out: MatchRow[] = [];
    for (const ids of chunk(unique(fromIds))) {
      const rows = await this.pages((from, to) =>
        this.client.from("friend_matches").select("*").eq("other_id", userId).in("user_id", ids).order("user_id").range(from, to)
      );
      for (const r of rows) out.push(matchFromRow(r));
    }
    return out;
  }

  async unreciprocatedInbound(userId: string): Promise<Array<{ userId: string; matchedAt: Date }>> {
    // By `other_id` (friend_matches_other_idx), then less the rows going back.
    const inbound = await this.pages((from, to) =>
      this.client.from("friend_matches").select("user_id, matched_at").eq("other_id", userId).order("user_id").range(from, to)
    );
    if (inbound.length === 0) return [];
    const back = new Set((await this.matchesFrom(userId)).map((r) => r.otherId));
    return inbound
      .filter((r) => !back.has(r.user_id as string))
      .map((r) => ({ userId: r.user_id as string, matchedAt: new Date(r.matched_at as string) }));
  }

  async setMatchDecision(userId: string, otherId: string, decision: "confirmed" | "rejected", now: Date): Promise<boolean> {
    const stamp = now.toISOString();
    const patch = decision === "confirmed" ? { confirmed_at: stamp, rejected_at: null } : { rejected_at: stamp, confirmed_at: null };
    const { data, error } = await this.client.from("friend_matches").update(patch).eq("user_id", userId).eq("other_id", otherId).select("user_id");
    if (error) throw error;
    return ((data ?? []) as Row[]).length > 0;
  }

  async deleteMatchesBetween(a: string, b: string): Promise<void> {
    const one = await this.client.from("friend_matches").delete().eq("user_id", a).eq("other_id", b);
    if (one.error) throw one.error;
    const two = await this.client.from("friend_matches").delete().eq("user_id", b).eq("other_id", a);
    if (two.error) throw two.error;
  }

  async deleteMatchesOf(userId: string): Promise<void> {
    const one = await this.client.from("friend_matches").delete().eq("user_id", userId);
    if (one.error) throw one.error;
    const two = await this.client.from("friend_matches").delete().eq("other_id", userId);
    if (two.error) throw two.error;
  }

  // --- blocks -----------------------------------------------------------

  async addBlock(userId: string, blockedId: string, now: Date): Promise<void> {
    const { error } = await this.client.from("friend_blocks").upsert(
      { user_id: userId, blocked_id: blockedId, created_at: now.toISOString() },
      { onConflict: "user_id,blocked_id", ignoreDuplicates: true },
    );
    if (error) throw error;
  }

  async removeBlock(userId: string, blockedId: string): Promise<void> {
    const { error } = await this.client.from("friend_blocks").delete().eq("user_id", userId).eq("blocked_id", blockedId);
    if (error) throw error;
  }

  async blocks(userId: string): Promise<{ blocked: string[]; blockedBy: string[] }> {
    const mine = await this.pages((from, to) =>
      this.client.from("friend_blocks").select("blocked_id").eq("user_id", userId).order("blocked_id").range(from, to)
    );
    const theirs = await this.pages((from, to) =>
      this.client.from("friend_blocks").select("user_id").eq("blocked_id", userId).order("user_id").range(from, to)
    );
    return {
      blocked: mine.map((r) => r.blocked_id as string),
      blockedBy: theirs.map((r) => r.user_id as string),
    };
  }

  // --- boops ------------------------------------------------------------

  async sendBoop(from: string, to: string, emoji: string, _now: Date): Promise<boolean> {
    const { data, error } = await this.client.rpc("friend_send_boop", { p_from: from, p_to: to, p_emoji: emoji });
    if (error) throw error;
    return data === true;
  }

  async boopsOf(userId: string): Promise<BoopRow[]> {
    const lo = await this.pages((from, to) =>
      this.client.from("friend_boops").select("*").eq("user_lo", userId).order("user_hi").range(from, to)
    );
    const hi = await this.pages((from, to) =>
      this.client.from("friend_boops").select("*").eq("user_hi", userId).order("user_lo").range(from, to)
    );
    return [...lo, ...hi].map(boopFromRow);
  }

  async markBoopsSeen(userId: string, fromIds: string[], now: Date): Promise<void> {
    const senders = unique(fromIds).filter((id) => id !== userId);
    const stamp = now.toISOString();
    for (const ids of chunk(senders)) {
      // The pair has the receiver in one column or the other; two updates
      // say so without an `or` filter built from ids.
      for (const column of ["user_lo", "user_hi"]) {
        const { error } = await this.client.from("friend_boops").update({ seen_at: stamp }).eq(column, userId).in("last_from", ids).is("seen_at", null);
        if (error) throw error;
      }
    }
  }

  async deleteBoopsBetween(a: string, b: string): Promise<void> {
    const { userLo, userHi } = boopPair(a, b);
    const { error } = await this.client.from("friend_boops").delete().eq("user_lo", userLo).eq("user_hi", userHi);
    if (error) throw error;
  }

  // --- reports ----------------------------------------------------------

  async addReport(row: ReportRow): Promise<void> {
    const { error } = await this.client.from("friend_reports").insert({
      reporter_id: row.reporterId,
      reported_id: row.reportedId,
      reason: row.reason,
      note: row.note,
      created_at: row.createdAt.toISOString(),
    });
    if (error) throw error;
  }

  async distinctReporters(reportedId: string, since: Date): Promise<number> {
    const { data, error } = await this.client.from("friend_reports").select("reporter_id").eq("reported_id", reportedId).gte("created_at", since.toISOString());
    if (error) throw error;
    return new Set(((data ?? []) as Row[]).map((r) => r.reporter_id as string)).size;
  }

  // --- push -------------------------------------------------------------

  async putPushToken(row: PushTokenRow, now: Date): Promise<void> {
    const { error } = await this.client.from("friend_push_tokens").upsert({
      token: row.token,
      user_id: row.userId,
      environment: row.environment,
      updated_at: now.toISOString(),
    }, { onConflict: "token" });
    if (error) throw error;
  }

  async deletePushToken(token: string): Promise<void> {
    const { error } = await this.client.from("friend_push_tokens").delete().eq("token", token);
    if (error) throw error;
  }

  async deletePushTokens(userId: string): Promise<void> {
    const { error } = await this.client.from("friend_push_tokens").delete().eq("user_id", userId);
    if (error) throw error;
  }

  async pushTokens(userId: string): Promise<PushTokenRow[]> {
    const { data, error } = await this.client.from("friend_push_tokens").select("token, user_id, environment").eq("user_id", userId);
    if (error) throw error;
    return ((data ?? []) as Row[]).map((r) => ({
      token: r.token as string,
      userId: r.user_id as string,
      environment: r.environment as "production" | "development",
    }));
  }

  // --- profile pictures -------------------------------------------------

  async setAvatar(userId: string, jpeg: Uint8Array, now: Date): Promise<number> {
    const { error } = await this.client.from("friend_avatars").upsert(
      { user_id: userId, jpeg: bytesToPgHex(jpeg), updated_at: now.toISOString() },
      { onConflict: "user_id" },
    );
    if (error) throw error;
    return Math.floor(now.getTime() / 1000);
  }

  async deleteAvatar(userId: string): Promise<void> {
    const { error } = await this.client.from("friend_avatars").delete().eq("user_id", userId);
    if (error) throw error;
  }

  async avatar(userId: string): Promise<{ jpeg: Uint8Array; version: number } | null> {
    const { data, error } = await this.client.from("friend_avatars").select("jpeg, updated_at").eq("user_id", userId).maybeSingle();
    if (error) throw error;
    if (!data) return null;
    const r = data as Row;
    return { jpeg: pgHexToBytes(r.jpeg), version: versionOf(r.updated_at) };
  }

  async avatarVersions(userIds: string[]): Promise<Map<string, number>> {
    const out = new Map<string, number>();
    // `jpeg` is not selected: a list needs versions, and 40 pictures in one
    // answer would be megabytes.
    for (const ids of chunk(unique(userIds), 40)) {
      const { data, error } = await this.client.from("friend_avatars").select("user_id, updated_at").in("user_id", ids);
      if (error) throw error;
      for (const r of (data ?? []) as Row[]) out.set(r.user_id as string, versionOf(r.updated_at));
    }
    return out;
  }

  // --- housekeeping -----------------------------------------------------

  async sweep(_now: Date, staleMatchesBefore: Date): Promise<number> {
    const { data, error } = await this.client.rpc("friend_sweep", { p_stale_before: staleMatchesBefore.toISOString() });
    if (error) throw error;
    return Number(data ?? 0);
  }
}
