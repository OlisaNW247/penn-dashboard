// The in-memory `FriendsStore`, for tests. It follows the contract's doc
// comments to the letter, INCLUDING the parts a naive map would forget: the
// cascade in `deleteProfile` (every row naming the user on either side goes,
// which is what Postgres does with `on delete cascade`), `claimPhone`'s
// release of the old number, and the single-row boop turn. A test that passes
// here but would fail on the real tables is worth nothing, so where the SQL
// does something clever this class does the same thing the plain way.
//
// Rows are copied on the way in and out so a test cannot change stored state
// by editing a returned object.
import type {
  BoopRow,
  CourseRow,
  FriendProfile,
  FriendsStore,
  InstructorCacheRow,
  MatchRow,
  PendingCode,
  PushTokenRow,
  ReportRow,
} from "./friendsStore.ts";
import { boopPair } from "./friendsStore.ts";

/** Two years: how long a suspension or block tombstone is kept. */
const TOMBSTONE_MS = 2 * 365 * 86_400_000;

export interface SeededEnrollment {
  userId: string;
  courseId: string;
  code: string;
  name: string | null;
  term: string | null;
  lastSeenAt: Date;
  /** `courses.section` of the Canvas site, when the test sets one. */
  section?: string | null;
}

export class MemoryFriendsStore implements FriendsStore {
  readonly rates = new Map<string, { windowStart: number; count: number }>();
  readonly codes = new Map<string, PendingCode>();
  readonly profiles = new Map<string, FriendProfile>();
  readonly hidden = new Map<string, string[]>();
  readonly past = new Map<string, Array<{ code: string; term: string; section?: string }>>();
  /** `friend_course_instructors`, keyed `code|semester`. */
  readonly instructors = new Map<string, InstructorCacheRow>();
  readonly enrollments: SeededEnrollment[] = [];
  readonly matches = new Map<string, MatchRow>();
  readonly blockRows = new Map<string, { userId: string; blockedId: string; at: Date }>();
  readonly boops = new Map<string, BoopRow>();
  reports: ReportRow[] = [];
  readonly tokens = new Map<string, PushTokenRow>();
  /** `friend_avatars`: one picture per profile, removed with it. */
  readonly avatars = new Map<string, { jpeg: Uint8Array; version: number }>();
  /** `friend_tombstones`: a suspension that outlives its profile, by mailbox key. */
  readonly tombstones = new Map<string, { suspendedAt: Date; createdAt: number }>();
  /** `friend_block_tombstones`: a block that outlives either profile, keyed
   *  `blockerKey|blockedKey`. */
  readonly blockTombstones = new Map<string, { blockerKey: string; blockedKey: string; createdAt: number }>();

  /** The clock for `rateCheck`, which has no `now` argument in the contract.
   *  Tests pass a fixed one. */
  private readonly clock: () => number;

  constructor(clock: () => number = () => Date.now()) {
    this.clock = clock;
  }

  // --- test hooks -------------------------------------------------------------

  /** Seeds one current class for a user (the `enrollments` row joined to `courses`). */
  setEnrollment(
    userId: string,
    courseId: string,
    code: string,
    name: string | null,
    term: string | null,
    lastSeenAt: Date,
    section: string | null = null,
  ): void {
    const i = this.enrollments.findIndex((e) => e.userId === userId && e.courseId === courseId);
    const row: SeededEnrollment = { userId, courseId, code, name, term, lastSeenAt, section };
    if (i >= 0) this.enrollments[i] = row;
    else this.enrollments.push(row);
  }

  /** The auth-user cascade: deleting the account removes the profile (and
   *  with it every row about it) and the pending code. */
  removeUser(userId: string): void {
    this.removeProfileRows(userId);
    this.codes.delete(userId);
    for (let i = this.enrollments.length - 1; i >= 0; i--) {
      if (this.enrollments[i].userId === userId) this.enrollments.splice(i, 1);
    }
  }

  // --- limits -----------------------------------------------------------------

  rateCheck(key: string, limit: number, windowSeconds: number): Promise<boolean> {
    const now = this.clock();
    const row = this.rates.get(key);
    if (row && now - row.windowStart < windowSeconds * 1000) {
      row.count += 1;
      return Promise.resolve(row.count <= limit);
    }
    this.rates.set(key, { windowStart: now, count: 1 });
    return Promise.resolve(1 <= limit);
  }

  // --- email codes ------------------------------------------------------------

  putCode(row: PendingCode): Promise<void> {
    this.codes.set(row.userId, { ...row });
    return Promise.resolve();
  }

  getCode(userId: string): Promise<PendingCode | null> {
    const row = this.codes.get(userId);
    return Promise.resolve(row ? { ...row } : null);
  }

  bumpCodeAttempts(userId: string): Promise<number> {
    const row = this.codes.get(userId);
    if (!row) return Promise.resolve(0);
    row.attempts += 1;
    return Promise.resolve(row.attempts);
  }

  deleteCode(userId: string): Promise<void> {
    this.codes.delete(userId);
    return Promise.resolve();
  }

  // --- profiles ---------------------------------------------------------------

  getProfile(userId: string): Promise<FriendProfile | null> {
    const p = this.profiles.get(userId);
    return Promise.resolve(p ? { ...p } : null);
  }

  getProfiles(userIds: string[]): Promise<FriendProfile[]> {
    const out: FriendProfile[] = [];
    for (const id of userIds) {
      const p = this.profiles.get(id);
      if (p) out.push({ ...p });
    }
    return Promise.resolve(out);
  }

  private profileOfKey(emailKey: string): FriendProfile | undefined {
    for (const p of this.profiles.values()) if (p.emailKey === emailKey) return p;
    return undefined;
  }

  profileByEmailKey(emailKey: string): Promise<FriendProfile | null> {
    const p = this.profileOfKey(emailKey);
    return Promise.resolve(p ? { ...p } : null);
  }

  /** What the `after insert` trigger does in Postgres. */
  private applyTombstones(profile: FriendProfile, now: Date): void {
    const t = this.tombstones.get(profile.emailKey);
    if (t) profile.suspendedAt = t.suspendedAt;
    for (const [key, row] of [...this.blockTombstones]) {
      if (row.blockerKey !== profile.emailKey && row.blockedKey !== profile.emailKey) continue;
      const blocker = this.profileOfKey(row.blockerKey);
      const blocked = this.profileOfKey(row.blockedKey);
      if (!blocker || !blocked || blocker.userId === blocked.userId) continue;
      const blockKey = `${blocker.userId}>${blocked.userId}`;
      if (!this.blockRows.has(blockKey)) this.blockRows.set(blockKey, { userId: blocker.userId, blockedId: blocked.userId, at: now });
      this.blockTombstones.delete(key);
    }
  }

  createProfile(userId: string, email: string, emailKey: string, now: Date): Promise<void> {
    if (this.profiles.has(userId)) return Promise.reject(new Error("friend profile exists for this user"));
    if (this.profileOfKey(emailKey)) return Promise.reject(new Error("friend profile exists for this mailbox"));
    const profile: FriendProfile = {
      userId,
      email,
      emailKey,
      verifiedAt: now,
      firstName: null,
      lastName: null,
      nameSource: null,
      nameSetAt: null,
      phoneHmac: null,
      phoneClaimHmac: null,
      visible: false,
      classYear: null,
      suspendedAt: null,
      lastMatchAt: null,
    };
    this.profiles.set(userId, profile);
    this.applyTombstones(profile, now);
    return Promise.resolve();
  }

  /** Everything `on delete cascade` removes in Postgres when a profile goes,
   *  and what the `before delete` trigger does first: remember a suspension
   *  and every block on either side as mailbox-keyed tombstones, and drop the
   *  user's rate rows (keys end in ":<user id>"). */
  private removeProfileRows(userId: string): void {
    const gone = this.profiles.get(userId);
    if (gone) {
      const at = this.clock();
      if (gone.suspendedAt) this.tombstones.set(gone.emailKey, { suspendedAt: gone.suspendedAt, createdAt: at });
      for (const row of this.blockRows.values()) {
        if (row.userId !== userId && row.blockedId !== userId) continue;
        const blocker = this.profiles.get(row.userId);
        const blocked = this.profiles.get(row.blockedId);
        if (!blocker || !blocked) continue;
        this.blockTombstones.set(`${blocker.emailKey}|${blocked.emailKey}`, { blockerKey: blocker.emailKey, blockedKey: blocked.emailKey, createdAt: at });
      }
      for (const key of [...this.rates.keys()]) if (key.endsWith(`:${userId}`)) this.rates.delete(key);
    }
    this.profiles.delete(userId);
    this.hidden.delete(userId);
    this.past.delete(userId);
    for (const [key, row] of [...this.matches]) {
      if (row.userId === userId || row.otherId === userId) this.matches.delete(key);
    }
    for (const [key, row] of [...this.blockRows]) {
      if (row.userId === userId || row.blockedId === userId) this.blockRows.delete(key);
    }
    for (const [key, row] of [...this.boops]) {
      if (row.userLo === userId || row.userHi === userId) this.boops.delete(key);
    }
    this.reports = this.reports.filter((r) => r.reporterId !== userId && r.reportedId !== userId);
    for (const [token, row] of [...this.tokens]) {
      if (row.userId === userId) this.tokens.delete(token);
    }
    this.avatars.delete(userId);
  }

  deleteProfile(userId: string): Promise<void> {
    this.removeProfileRows(userId);
    return Promise.resolve();
  }

  private mustProfile(userId: string): FriendProfile {
    const p = this.profiles.get(userId);
    if (!p) throw new Error("no friend profile for this user");
    return p;
  }

  setName(userId: string, firstName: string, lastName: string, now: Date): Promise<void> {
    const p = this.mustProfile(userId);
    p.firstName = firstName;
    p.lastName = lastName;
    p.nameSource = "canvas";
    p.nameSetAt = now;
    return Promise.resolve();
  }

  claimPhone(userId: string, phoneHmac: string, _now: Date): Promise<"held" | "contested"> {
    const p = this.mustProfile(userId);
    for (const other of this.profiles.values()) {
      if (other.userId !== userId && other.phoneHmac === phoneHmac) {
        // Parked. The caller's current number is KEPT: clearing it would
        // empty their own results exactly when the number is registered.
        p.phoneClaimHmac = phoneHmac;
        return Promise.resolve("contested");
      }
    }
    // Held (or already held): a new number releases the old one.
    p.phoneHmac = phoneHmac;
    p.phoneClaimHmac = null;
    return Promise.resolve("held");
  }

  setVisible(userId: string, visible: boolean): Promise<void> {
    this.mustProfile(userId).visible = visible;
    return Promise.resolve();
  }

  setClassYear(userId: string, classYear: number | null): Promise<void> {
    this.mustProfile(userId).classYear = classYear;
    return Promise.resolve();
  }

  setSuspended(userId: string, at: Date | null): Promise<void> {
    this.mustProfile(userId).suspendedAt = at;
    return Promise.resolve();
  }

  setLastMatchAt(userId: string, now: Date): Promise<void> {
    this.mustProfile(userId).lastMatchAt = now;
    return Promise.resolve();
  }

  profilesByPhoneHmacs(hmacs: string[]): Promise<FriendProfile[]> {
    const wanted = new Set(hmacs);
    const out: FriendProfile[] = [];
    for (const p of this.profiles.values()) if (p.phoneHmac !== null && wanted.has(p.phoneHmac)) out.push({ ...p });
    return Promise.resolve(out);
  }

  // --- classes ----------------------------------------------------------------

  setHiddenCourses(userId: string, codes: string[]): Promise<void> {
    if (codes.length === 0) this.hidden.delete(userId);
    else this.hidden.set(userId, [...codes]);
    return Promise.resolve();
  }

  hiddenCourses(userIds: string[]): Promise<Map<string, string[]>> {
    const out = new Map<string, string[]>();
    for (const id of userIds) {
      const codes = this.hidden.get(id);
      if (codes && codes.length > 0) out.set(id, [...codes]);
    }
    return Promise.resolve(out);
  }

  replacePastCourses(userId: string, courses: Array<{ code: string; term: string; section?: string }>): Promise<void> {
    if (courses.length === 0) this.past.delete(userId);
    else this.past.set(userId, courses.map((c) => ({ ...c })));
    return Promise.resolve();
  }

  pastCourses(userIds: string[], codes?: string[]): Promise<CourseRow[]> {
    const out: CourseRow[] = [];
    for (const id of userIds) {
      for (const c of this.past.get(id) ?? []) {
        if (codes && !codes.includes(c.code)) continue;
        out.push({ userId: id, courseId: null, code: c.code, name: null, term: c.term, ...(c.section ? { section: c.section } : {}) });
      }
    }
    return Promise.resolve(out);
  }

  currentCourses(userIds: string[], since: Date): Promise<CourseRow[]> {
    const wanted = new Set(userIds);
    const out: CourseRow[] = [];
    for (const e of this.enrollments) {
      if (!wanted.has(e.userId) || e.lastSeenAt.getTime() < since.getTime()) continue;
      out.push({
        userId: e.userId,
        courseId: e.courseId,
        code: e.code,
        name: e.name,
        term: e.term,
        ...(e.section ? { section: e.section } : {}),
      });
    }
    return Promise.resolve(out);
  }

  // --- instructor cache -------------------------------------------------------

  instructorCache(pairs: Array<{ code: string; semester: string }>): Promise<InstructorCacheRow[]> {
    const out: InstructorCacheRow[] = [];
    for (const p of pairs) {
      const row = this.instructors.get(`${p.code}|${p.semester}`);
      if (row) out.push({ ...row, lecture: structuredClone(row.lecture) });
    }
    return Promise.resolve(out);
  }

  putInstructorCache(row: InstructorCacheRow): Promise<void> {
    this.instructors.set(`${row.code}|${row.semester}`, { ...row, lecture: structuredClone(row.lecture) });
    return Promise.resolve();
  }

  // --- matches ----------------------------------------------------------------

  recordMatches(userId: string, otherIds: string[], now: Date): Promise<void> {
    for (const otherId of otherIds) {
      if (otherId === userId) continue;
      const key = `${userId}>${otherId}`;
      const existing = this.matches.get(key);
      if (existing) existing.lastSeenAt = now;
      else this.matches.set(key, { userId, otherId, matchedAt: now, lastSeenAt: now, confirmedAt: null, rejectedAt: null });
    }
    return Promise.resolve();
  }

  matchesFrom(userId: string): Promise<MatchRow[]> {
    return Promise.resolve([...this.matches.values()].filter((r) => r.userId === userId).map((r) => ({ ...r })));
  }

  matchesTo(userId: string, fromIds: string[]): Promise<MatchRow[]> {
    const from = new Set(fromIds);
    return Promise.resolve([...this.matches.values()].filter((r) => r.otherId === userId && from.has(r.userId)).map((r) => ({ ...r })));
  }

  unreciprocatedInbound(userId: string): Promise<Array<{ userId: string; matchedAt: Date }>> {
    return Promise.resolve(
      [...this.matches.values()]
        .filter((r) => r.otherId === userId && !this.matches.has(`${userId}>${r.userId}`))
        .map((r) => ({ userId: r.userId, matchedAt: r.matchedAt })),
    );
  }

  setMatchDecision(userId: string, otherId: string, decision: "confirmed" | "rejected", now: Date): Promise<boolean> {
    const row = this.matches.get(`${userId}>${otherId}`);
    if (!row) return Promise.resolve(false);
    if (decision === "confirmed") {
      row.confirmedAt = now;
      row.rejectedAt = null;
    } else {
      row.rejectedAt = now;
      row.confirmedAt = null;
    }
    return Promise.resolve(true);
  }

  deleteMatchesBetween(a: string, b: string): Promise<void> {
    this.matches.delete(`${a}>${b}`);
    this.matches.delete(`${b}>${a}`);
    return Promise.resolve();
  }

  deleteMatchesOf(userId: string): Promise<void> {
    for (const [key, row] of [...this.matches]) {
      if (row.userId === userId || row.otherId === userId) this.matches.delete(key);
    }
    return Promise.resolve();
  }

  // --- blocks -----------------------------------------------------------------

  addBlock(userId: string, blockedId: string, now: Date): Promise<void> {
    const key = `${userId}>${blockedId}`;
    if (!this.blockRows.has(key)) this.blockRows.set(key, { userId, blockedId, at: now });
    return Promise.resolve();
  }

  removeBlock(userId: string, blockedId: string): Promise<void> {
    this.blockRows.delete(`${userId}>${blockedId}`);
    return Promise.resolve();
  }

  blocks(userId: string): Promise<{ blocked: string[]; blockedBy: string[] }> {
    const blocked: string[] = [];
    const blockedBy: string[] = [];
    for (const row of this.blockRows.values()) {
      if (row.userId === userId) blocked.push(row.blockedId);
      if (row.blockedId === userId) blockedBy.push(row.userId);
    }
    return Promise.resolve({ blocked, blockedBy });
  }

  // --- boops ------------------------------------------------------------------

  sendBoop(from: string, to: string, emoji: string, now: Date): Promise<boolean> {
    // Both sides must exist, as the foreign keys require in Postgres.
    if (!this.profiles.has(from) || !this.profiles.has(to)) return Promise.resolve(false);
    const { userLo, userHi } = boopPair(from, to);
    const key = `${userLo}|${userHi}`;
    const row = this.boops.get(key);
    if (row && row.lastFrom === from) return Promise.resolve(false);
    this.boops.set(key, { userLo, userHi, lastFrom: from, emoji, lastAt: now, seenAt: null });
    return Promise.resolve(true);
  }

  boopsOf(userId: string): Promise<BoopRow[]> {
    return Promise.resolve([...this.boops.values()].filter((r) => r.userLo === userId || r.userHi === userId).map((r) => ({ ...r })));
  }

  markBoopsSeen(userId: string, fromIds: string[], now: Date): Promise<void> {
    const from = new Set(fromIds);
    for (const row of this.boops.values()) {
      const involved = row.userLo === userId || row.userHi === userId;
      if (involved && row.lastFrom !== userId && from.has(row.lastFrom) && row.seenAt === null) row.seenAt = now;
    }
    return Promise.resolve();
  }

  deleteBoopsBetween(a: string, b: string): Promise<void> {
    const { userLo, userHi } = boopPair(a, b);
    this.boops.delete(`${userLo}|${userHi}`);
    return Promise.resolve();
  }

  // --- reports ----------------------------------------------------------------

  addReport(row: ReportRow): Promise<void> {
    this.reports.push({ ...row });
    return Promise.resolve();
  }

  distinctReporters(reportedId: string, since: Date): Promise<number> {
    const who = new Set<string>();
    for (const r of this.reports) {
      if (r.reportedId === reportedId && r.createdAt.getTime() >= since.getTime()) who.add(r.reporterId);
    }
    return Promise.resolve(who.size);
  }

  // --- push -------------------------------------------------------------------

  putPushToken(row: PushTokenRow, _now: Date): Promise<void> {
    this.tokens.set(row.token, { ...row });
    return Promise.resolve();
  }

  deletePushToken(token: string): Promise<void> {
    this.tokens.delete(token);
    return Promise.resolve();
  }

  deletePushTokens(userId: string): Promise<void> {
    for (const [token, row] of [...this.tokens]) if (row.userId === userId) this.tokens.delete(token);
    return Promise.resolve();
  }

  pushTokens(userId: string): Promise<PushTokenRow[]> {
    return Promise.resolve([...this.tokens.values()].filter((t) => t.userId === userId).map((t) => ({ ...t })));
  }

  // --- profile pictures -------------------------------------------------------

  setAvatar(userId: string, jpeg: Uint8Array, now: Date): Promise<number> {
    // The foreign key: no profile, no picture.
    if (!this.profiles.has(userId)) return Promise.reject(new Error("no friend profile for this user"));
    // The table's check, so a test cannot store what Postgres would refuse.
    if (jpeg.length < 4 || jpeg.length > 65536) return Promise.reject(new Error("avatar size check failed"));
    const version = Math.floor(now.getTime() / 1000);
    this.avatars.set(userId, { jpeg: new Uint8Array(jpeg), version });
    return Promise.resolve(version);
  }

  deleteAvatar(userId: string): Promise<void> {
    this.avatars.delete(userId);
    return Promise.resolve();
  }

  avatar(userId: string): Promise<{ jpeg: Uint8Array; version: number } | null> {
    const row = this.avatars.get(userId);
    return Promise.resolve(row ? { jpeg: new Uint8Array(row.jpeg), version: row.version } : null);
  }

  avatarVersions(userIds: string[]): Promise<Map<string, number>> {
    const out = new Map<string, number>();
    for (const id of userIds) {
      const row = this.avatars.get(id);
      if (row) out.set(id, row.version);
    }
    return Promise.resolve(out);
  }

  // --- housekeeping -----------------------------------------------------------

  sweep(now: Date, staleMatchesBefore: Date): Promise<number> {
    let removed = 0;
    for (const [userId, code] of [...this.codes]) {
      if (code.expiresAt.getTime() <= now.getTime()) {
        this.codes.delete(userId);
        removed += 1;
      }
    }
    for (const [key, row] of [...this.rates]) {
      if (now.getTime() - row.windowStart >= 86_400_000) {
        this.rates.delete(key);
        removed += 1;
      }
    }
    for (const [key, row] of [...this.matches]) {
      const reverse = this.matches.has(`${row.otherId}>${row.userId}`);
      if (!reverse && row.lastSeenAt.getTime() < staleMatchesBefore.getTime()) {
        this.matches.delete(key);
        removed += 1;
      }
    }
    const cutoff = now.getTime() - TOMBSTONE_MS;
    for (const [key, row] of [...this.blockTombstones]) {
      if (row.createdAt < cutoff) {
        this.blockTombstones.delete(key);
        removed += 1;
      }
    }
    for (const [key, row] of [...this.tombstones]) {
      if (row.createdAt < cutoff) {
        this.tombstones.delete(key);
        removed += 1;
      }
    }
    return Promise.resolve(removed);
  }
}
