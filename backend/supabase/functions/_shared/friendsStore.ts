// The storage contract for "friends in your classes" (docs/FRIENDS_BACKEND.md).
//
// Two implementations sit behind it, as with the agent connection and the
// Sweeper wake: `friendsStoreMemory.ts` for tests and
// `friendsStorePostgrest.ts` for the deployed functions. Every RULE of the
// feature (who may see whom, mutuality, the name-change lock, the boop turn,
// what a response may carry) lives in `friends.ts`, on top of this
// interface, so the memory store's tests exercise the same code production
// runs. The store is deliberately dumb: it reads and writes rows. The four
// places where it is not dumb are the ones that must be atomic in Postgres,
// and each says so below: `rateCheck`, `bumpCodeAttempts`, `claimPhone` and
// `sendBoop`.
//
// What may be stored, which is the privacy argument:
//   - Only people who use the feature. A contact who is not a verified,
//     visible Smooth user leaves no row, no hash and no log line.
//   - A phone number only as HMAC-SHA256(pepper, SHA-256(E.164)), hex. The
//     pepper is a function secret (`LHF_FRIENDS_PEPPER`) and never reaches
//     the database, so a database dump alone cannot be brute-forced back to
//     numbers. The SHA-256 the phone sends is never written anywhere.
//   - Course codes, course names and terms. Never a time, a room or a
//     section.
//
// Dates are `Date` objects on this side of the interface; the Postgrest
// implementation converts to and from ISO strings.

/** A verified Penn student who has started the feature. The root row: every
 *  other friends table references it with `on delete cascade`, so deleting
 *  a profile removes every row that names the user ON EITHER SIDE (their
 *  matches and other people's matches to them, boops, blocks, reports,
 *  hidden classes, past classes, push tokens). */
export interface FriendProfile {
  userId: string;
  /** The verified address, lowercased, as typed (where the code was sent). */
  email: string;
  /** HMAC(pepper, "email:" + canonical address), hex: the identity of the
   *  MAILBOX (`local@upenn.edu` whatever the allowed host). Unique: one
   *  profile per mailbox. Also what suspensions and blocks are remembered
   *  under after the profile is deleted. Never sent to a phone. */
  emailKey: string;
  verifiedAt: Date;
  /** Null until the phone has sent the name. See `nameSource`. */
  firstName: string | null;
  lastName: string | null;
  /** Where the name came from. "canvas" is a name the phone read from
   *  Canvas and sent: forgeable by a modified client, and the docs say so. */
  nameSource: "canvas" | null;
  nameSetAt: Date | null;
  /** The number this profile HOLDS and is matched on. Unique across profiles. */
  phoneHmac: string | null;
  /** A number this profile asked for while another profile held it. Never
   *  matched on. Kept so a holder leaving can be followed by a clean
   *  re-claim, and so support can see a dispute. */
  phoneClaimHmac: string | null;
  /** "show me to my contacts". Off by default. */
  visible: boolean;
  /** Graduation year the student typed, e.g. 2028. Optional, unverified. */
  classYear: number | null;
  /** Set by an operator (or the three-reporter rule) to take a profile out
   *  of every result without deleting the evidence. */
  suspendedAt: Date | null;
  /** When this phone last uploaded its contacts (`match`), null until it
   *  has. The nudge is only for matches made after this: an upload that is
   *  older than a match row could not have answered it, a newer one already
   *  did all it can. */
  lastMatchAt: Date | null;
}

/** The one pending email code an account may have. Replaced by a resend. */
export interface PendingCode {
  userId: string;
  email: string;
  /** HMAC(pepper, `${userId}:${email}:${code}`), hex. Never the code. */
  codeHmac: string;
  expiresAt: Date;
  attempts: number;
}

/** A directed row: `userId` uploaded a contact hash that matched `otherId`.
 *  It says "userId has otherId's number", nothing about the reverse. A
 *  candidate exists for `userId` only when the reverse row exists too, and
 *  a friendship only when both rows are confirmed. */
export interface MatchRow {
  userId: string;
  otherId: string;
  matchedAt: Date;
  /** Refreshed by every upload that still contains the number. */
  lastSeenAt: Date;
  /** `userId`'s phone compared its contact card's name with `otherId`'s
   *  verified name and they agreed. */
  confirmedAt: Date | null;
  /** `userId`'s phone compared the names and they did not agree. */
  rejectedAt: Date | null;
}

/** The latest boop between two people, one row per unordered pair
 *  (`userLo < userHi` as strings). Only the latest is kept: the feature
 *  needs whose turn it is, not a history. */
export interface BoopRow {
  userLo: string;
  userHi: string;
  lastFrom: string;
  emoji: string;
  lastAt: Date;
  /** When the receiver's phone showed it. Null means pending. */
  seenAt: Date | null;
}

export interface CourseRow {
  userId: string;
  /** Canvas course id for a current class; null for a past class. */
  courseId: string | null;
  code: string;
  name: string | null;
  term: string | null;
  /** The section number ("001"): on a past class, what the phone uploaded
   *  with it; on a current class, `courses.section`. Present only when
   *  known, so a row without one keeps the shape it always had. Used inside
   *  the server to compare professors and never copied into an answer. */
  section?: string;
}

/** One cached Penn Labs answer: lecture section number -> instructor keys
 *  (Penn Labs instructor id, else the lowercased name). Public course data,
 *  no user id. */
export interface InstructorCacheRow {
  /** The friends form of a course code, "CIS 2400". */
  code: string;
  /** Penn Labs' semester code, "2025C". */
  semester: string;
  lecture: Record<string, string[]>;
  fetchedAt: Date;
}

export type ReportReason = "impersonation" | "harassment" | "not_a_student" | "other";

export interface ReportRow {
  reporterId: string;
  reportedId: string;
  reason: ReportReason;
  /** At most 500 characters, the reporter's own words. */
  note: string | null;
  createdAt: Date;
}

export interface PushTokenRow {
  token: string;
  userId: string;
  environment: "production" | "development";
}

export interface FriendsStore {
  // --- limits -----------------------------------------------------------
  /** Counts one hit against `key` and answers whether it is within
   *  `limit` per `windowSeconds`. ATOMIC (one statement in Postgres, the
   *  `agent_rate_check` pattern). Keys never hold a raw address, email or
   *  number: the caller hashes them first. */
  rateCheck(key: string, limit: number, windowSeconds: number): Promise<boolean>;

  // --- email codes ------------------------------------------------------
  /** Stores the account's pending code, replacing any earlier one. */
  putCode(row: PendingCode): Promise<void>;
  getCode(userId: string): Promise<PendingCode | null>;
  /** Adds one failed attempt and returns the new count. ATOMIC. Returns 0
   *  when there is no pending code. */
  bumpCodeAttempts(userId: string): Promise<number>;
  deleteCode(userId: string): Promise<void>;

  // --- profiles ---------------------------------------------------------
  getProfile(userId: string): Promise<FriendProfile | null>;
  /** Profiles for these ids, in any order; unknown ids are simply absent. */
  getProfiles(userIds: string[]): Promise<FriendProfile[]>;
  profileByEmailKey(emailKey: string): Promise<FriendProfile | null>;
  /** Creates the profile of a just-verified account: not visible, no name,
   *  no number. Fails if the user or the mailbox already has one. A mailbox
   *  with a suspension tombstone starts suspended, and every block tombstone
   *  naming it whose other mailbox also has a profile becomes a block again
   *  (the tombstone is consumed): leaving and coming back clears neither. */
  createProfile(userId: string, email: string, emailKey: string, now: Date): Promise<void>;
  /** Deletes the profile and, by cascade, every friends row naming the
   *  user on either side. Before it goes, a suspension and every block with
   *  the user on either side are remembered as tombstones keyed by mailbox
   *  hash, and the user's rate rows are deleted. Deleting nothing is not an
   *  error. Postgres does this in a trigger, because the profile is also
   *  deleted by delete-account and the auth-user cascade. */
  deleteProfile(userId: string): Promise<void>;
  setName(userId: string, firstName: string, lastName: string, now: Date): Promise<void>;
  /** Asks for a number. ATOMIC against the unique index: "held" when this
   *  profile now holds it (or already did), "contested" when another
   *  profile holds it, in which case `phoneClaimHmac` is set and the
   *  caller's current `phoneHmac` is KEPT. Clearing it would make the
   *  caller's own results empty exactly when the number is registered, an
   *  oracle for who uses Smooth. A "held" claim for a new number releases
   *  the old one and clears `phoneClaimHmac`. */
  claimPhone(userId: string, phoneHmac: string, now: Date): Promise<"held" | "contested">;
  setVisible(userId: string, visible: boolean): Promise<void>;
  setClassYear(userId: string, classYear: number | null): Promise<void>;
  setSuspended(userId: string, at: Date | null): Promise<void>;
  /** Records a contact upload (`lastMatchAt`). */
  setLastMatchAt(userId: string, now: Date): Promise<void>;
  /** Profiles HOLDING any of these numbers (never `phoneClaimHmac`). */
  profilesByPhoneHmacs(hmacs: string[]): Promise<FriendProfile[]>;

  // --- classes ----------------------------------------------------------
  /** Replaces the user's hidden course codes (normalised, e.g. "CIS 2400"). */
  setHiddenCourses(userId: string, codes: string[]): Promise<void>;
  /** Hidden codes per user; a user with none is absent from the map. */
  hiddenCourses(userIds: string[]): Promise<Map<string, string[]>>;
  /** Replaces the user's past classes. `section` is optional and already
   *  validated (1 to 4 digits) by `friends.ts`; the table checks it too. */
  replacePastCourses(userId: string, courses: Array<{ code: string; term: string; section?: string }>): Promise<void>;
  /** Past classes of these users; when `codes` is given, only those codes. */
  pastCourses(userIds: string[], codes?: string[]): Promise<CourseRow[]>;
  /** Current classes of these users: their `enrollments` rows seen at or
   *  after `since`, joined to `courses` for code, name and term. The store
   *  returns every such row; `friends.ts` drops sites that are not classes. */
  currentCourses(userIds: string[], since: Date): Promise<CourseRow[]>;

  // --- instructor cache -------------------------------------------------
  /** The cached lecture instructors for these (course code, semester)
   *  pairs; a pair never cached is absent. Public course data with no user
   *  id (`friend_course_instructors`). */
  instructorCache(pairs: Array<{ code: string; semester: string }>): Promise<InstructorCacheRow[]>;
  /** Stores or replaces one cache row. */
  putInstructorCache(row: InstructorCacheRow): Promise<void>;

  // --- matches ----------------------------------------------------------
  /** Upserts one row per `otherId`: a new row gets `matchedAt = lastSeenAt
   *  = now`; an existing row only has `lastSeenAt` moved and keeps its
   *  decision. */
  recordMatches(userId: string, otherIds: string[], now: Date): Promise<void>;
  /** Rows where `userId` is the uploader. */
  matchesFrom(userId: string): Promise<MatchRow[]>;
  /** Rows where `userId` is the one matched, restricted to these uploaders. */
  matchesTo(userId: string, fromIds: string[]): Promise<MatchRow[]>;
  /** Uploaders with a row naming `userId` that `userId` has no row back to,
   *  with when each row was first made. */
  unreciprocatedInbound(userId: string): Promise<Array<{ userId: string; matchedAt: Date }>>;
  /** Records the phone's name check on an existing row and clears the
   *  opposite decision. Returns false when there is no such row. */
  setMatchDecision(userId: string, otherId: string, decision: "confirmed" | "rejected", now: Date): Promise<boolean>;
  /** Deletes the rows in both directions between two users. */
  deleteMatchesBetween(a: string, b: string): Promise<void>;
  /** Deletes every match row naming the user on either side (a name
   *  change: both sides must check the new name). */
  deleteMatchesOf(userId: string): Promise<void>;

  // --- blocks -----------------------------------------------------------
  addBlock(userId: string, blockedId: string, now: Date): Promise<void>;
  removeBlock(userId: string, blockedId: string): Promise<void>;
  /** Who `userId` blocked, and who blocked `userId`. */
  blocks(userId: string): Promise<{ blocked: string[]; blockedBy: string[] }>;

  // --- boops ------------------------------------------------------------
  /** Sends a boop if it is the sender's turn. ATOMIC: with no row for the
   *  pair it inserts one; with a row whose `lastFrom` is the receiver it
   *  overwrites it (the boop back); with a row whose `lastFrom` is the
   *  sender it changes nothing and returns false. */
  sendBoop(from: string, to: string, emoji: string, now: Date): Promise<boolean>;
  /** Every pair row the user is part of. */
  boopsOf(userId: string): Promise<BoopRow[]>;
  /** Marks boops sent TO `userId` by these senders as seen. */
  markBoopsSeen(userId: string, fromIds: string[], now: Date): Promise<void>;
  deleteBoopsBetween(a: string, b: string): Promise<void>;

  // --- reports ----------------------------------------------------------
  addReport(row: ReportRow): Promise<void>;
  /** How many different people reported `reportedId` since `since`. */
  distinctReporters(reportedId: string, since: Date): Promise<number>;

  // --- push -------------------------------------------------------------
  /** Stores a device token for the user. A token belongs to one user: a
   *  token already stored for someone else moves. */
  putPushToken(row: PushTokenRow, now: Date): Promise<void>;
  deletePushToken(token: string): Promise<void>;
  deletePushTokens(userId: string): Promise<void>;
  pushTokens(userId: string): Promise<PushTokenRow[]>;

  // --- profile pictures -------------------------------------------------
  /** Stores (or replaces) the user's picture and returns its version: the
   *  whole epoch seconds of `now`, which is also the row's `updated_at`, so a
   *  phone can cache by version and refetch only when it changes. The bytes
   *  are already validated by `friends.ts`; the table's check is a second
   *  line. The user must have a profile (the row hangs off it). */
  setAvatar(userId: string, jpeg: Uint8Array, now: Date): Promise<number>;
  /** Removes the picture. Removing nothing is not an error. */
  deleteAvatar(userId: string): Promise<void>;
  /** The picture and its version, or null. Deleting the profile removes the
   *  picture by cascade, so there is no separate cleanup. */
  avatar(userId: string): Promise<{ jpeg: Uint8Array; version: number } | null>;
  /** Versions only, never bytes, for these users; a user with no picture is
   *  absent from the map. */
  avatarVersions(userIds: string[]): Promise<Map<string, number>>;

  // --- housekeeping -----------------------------------------------------
  /** Deletes what nothing can use any more and returns how many rows went:
   *  codes past their expiry, rate rows idle for a day, match rows
   *  with no reverse row whose `lastSeenAt` is before `staleMatchesBefore`,
   *  and suspension and block tombstones older than two years. */
  sweep(now: Date, staleMatchesBefore: Date): Promise<number>;
}

/** The pair key for `BoopRow`: the two ids in string order. */
export function boopPair(a: string, b: string): { userLo: string; userHi: string } {
  return a < b ? { userLo: a, userHi: b } : { userLo: b, userHi: a };
}
