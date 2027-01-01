// Contact matching, friendship, visibility and what a response may carry
// (docs/FRIENDS_BACKEND.md). The enumeration defence is the centre of it: a
// one-sided upload reveals nothing, byte for byte the same as uploading a
// number nobody owns.
import { strict as assert } from "node:assert";
import {
  blockUser,
  decideMatch,
  friendDetail,
  friendsInCourse,
  listBlocked,
  listFriends,
  matchContacts,
  putPastCourses,
  reportUser,
  sendBoopTo,
  setSettings,
  tookCourses,
  unblockUser,
} from "../supabase/functions/_shared/friends.ts";
import { befriend, confirm, failure, keys, onboard, setupProfile, sha256Hex, upload, type U, verified, World } from "./support/friendsHarness.ts";

const EMPTY = { candidates: [], friends: [], boops: [] };

function enroll(w: World, who: U, courseId: string, code: string, name: string | null = "A class", term: string | null = "fall 2026") {
  w.store.setEnrollment(who.id, courseId, code, name, term, w.at);
}

async function pair(): Promise<{ w: World; maya: U; noor: U }> {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  return { w, maya, noor };
}

Deno.test("friends matching: a one-sided upload reveals nothing, identical to an unregistered number", async () => {
  const { w, maya, noor } = await pair();
  const stranger = await sha256Hex("+19990009999");
  const toRegistered = await matchContacts(w.friends(), maya.id, { hashes: [noor.hash] });
  const toNobody = await matchContacts(w.friends(), maya.id, { hashes: [stranger] });
  assert.strictEqual(JSON.stringify(toRegistered), JSON.stringify(toNobody));
  assert.strictEqual(JSON.stringify(toRegistered), JSON.stringify(EMPTY));
  // The uploader's own row exists (a directed row about a real user) but is invisible.
  assert.strictEqual(w.store.matches.size, 1);
  // The other side learns nothing either until their own upload names the
  // uploader, beyond the unnamed, uncounted nudge to upload.
  assert.deepStrictEqual(await listFriends(w.friends(), noor.id), { ...EMPTY, nudge: true });
});

Deno.test("friends matching: mutual numbers make candidates on both sides, with names", async () => {
  const { w, maya, noor } = await pair();
  await upload(w, maya, [noor]);
  const noorSide = await upload(w, noor, [maya]);
  // A `match` answer also says which of the caller's own uploaded hashes
  // matched, so the phone checks the name against that one contact card.
  assert.deepStrictEqual(noorSide.candidates, [{ id: maya.id, firstName: "Maya", lastName: "Rao", hash: maya.hash }]);
  assert.deepStrictEqual(keys(noorSide.candidates[0]), ["firstName", "hash", "id", "lastName"]);
  const mayaSide = await listFriends(w.friends(), maya.id);
  assert.deepStrictEqual(mayaSide.candidates, [{ id: noor.id, firstName: "Noor", lastName: "Khan" }]);
  assert.deepStrictEqual(mayaSide.friends, []);
});

Deno.test("friends matching: a friendship exists only after BOTH confirm", async () => {
  const { w, maya, noor } = await pair();
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  await confirm(w, maya, noor);
  const mayaSide = await listFriends(w.friends(), maya.id);
  assert.deepStrictEqual(mayaSide, EMPTY);
  assert.strictEqual((await listFriends(w.friends(), noor.id)).candidates.length, 1);
  await confirm(w, noor, maya);
  const a = await listFriends(w.friends(), maya.id);
  const b = await listFriends(w.friends(), noor.id);
  assert.deepStrictEqual(a.candidates, []);
  assert.strictEqual(a.friends.length, 1);
  assert.strictEqual(a.friends[0].id, noor.id);
  assert.strictEqual(b.friends[0].id, maya.id);
  assert.deepStrictEqual(keys(a.friends[0]), ["boop", "classYear", "firstName", "id", "lastName", "shared"].sort());
  assert.strictEqual(a.friends[0].boop, "can_send");
});

Deno.test("friends matching: reject hides the candidate, and a re-upload does not bring it back", async () => {
  const { w, maya, noor } = await pair();
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  await decideMatch(w.friends(), maya.id, { userId: noor.id }, "rejected");
  assert.deepStrictEqual(await listFriends(w.friends(), maya.id), EMPTY);
  assert.deepStrictEqual(await upload(w, maya, [noor]), EMPTY);
  // The other side still sees a candidate; nothing tells them they were rejected.
  assert.strictEqual((await listFriends(w.friends(), noor.id)).candidates.length, 1);
  await confirm(w, noor, maya);
  assert.deepStrictEqual((await listFriends(w.friends(), noor.id)).friends, []);
});

Deno.test("friends matching: a user who is not visible never appears", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const hidden = await onboard(w, "noor1", "Noor", "Khan", { visible: false });
  assert.deepStrictEqual(await upload(w, maya, [hidden]), EMPTY);
  assert.strictEqual(w.store.matches.size, 0);
  // Their own upload is empty too: a caller who is not active gets empty shapes.
  assert.deepStrictEqual(await upload(w, hidden, [maya]), EMPTY);
  assert.deepStrictEqual(await listFriends(w.friends(), hidden.id), EMPTY);
  assert.deepStrictEqual(await friendsInCourse(w.friends(), hidden.id, { courseId: "c1" }), { friends: [] });
  assert.deepStrictEqual(await tookCourses(w.friends(), hidden.id, { codes: ["CIS 2400"] }), { courses: [] });
  assert.deepStrictEqual(await listBlocked(w.friends(), hidden.id), { blocked: [] });
});

Deno.test("friends matching: turning visible off removes a friend from list, course, took and friend at once", async () => {
  const { w, maya, noor } = await pair();
  await befriend(w, maya, noor);
  enroll(w, maya, "c1", "CIS 2400");
  enroll(w, noor, "c1", "CIS 2400");
  await putPastCourses(w.friends(), noor.id, { courses: [{ code: "math1400", term: "Fall 2025" }] });
  enroll(w, maya, "c9", "MATH 1400");

  assert.strictEqual((await listFriends(w.friends(), maya.id)).friends.length, 1);
  assert.strictEqual((await friendsInCourse(w.friends(), maya.id, { courseId: "c1" })).friends.length, 1);
  assert.strictEqual((await tookCourses(w.friends(), maya.id, { codes: ["MATH 1400"] })).courses.length, 1);
  assert.strictEqual((await friendDetail(w.friends(), maya.id, { userId: noor.id })).id, noor.id);

  await setSettings(w.friends(), noor.id, { visible: false });
  assert.strictEqual(w.store.past.has(noor.id), false);
  assert.deepStrictEqual(await listFriends(w.friends(), maya.id), EMPTY);
  assert.deepStrictEqual(await friendsInCourse(w.friends(), maya.id, { courseId: "c1" }), { friends: [] });
  assert.deepStrictEqual(await tookCourses(w.friends(), maya.id, { codes: ["MATH 1400"] }), { courses: [] });
  const gone = await failure(friendDetail(w.friends(), maya.id, { userId: noor.id }));
  assert.strictEqual(gone.status, 404);
  assert.strictEqual(gone.code, "not_found");

  // Nothing was deleted: turning it back on brings the friendship back.
  await setSettings(w.friends(), noor.id, { visible: true });
  assert.strictEqual((await listFriends(w.friends(), maya.id)).friends.length, 1);
});

Deno.test("friends matching: a hidden class removes the friend for that code only", async () => {
  const { w, maya, noor } = await pair();
  await befriend(w, maya, noor);
  enroll(w, maya, "c1", "CIS 2400", "Programming");
  enroll(w, noor, "c1", "CIS 2400", "Programming");
  enroll(w, maya, "c2", "MATH 1400", "Calculus");
  enroll(w, noor, "c2", "MATH 1400", "Calculus");
  await putPastCourses(w.friends(), noor.id, { courses: [{ code: "CIS 2400", term: "spring 2025" }] });

  const before = await listFriends(w.friends(), maya.id);
  assert.deepStrictEqual(before.friends[0].shared.map((s) => s.code), ["CIS 2400", "MATH 1400"]);
  assert.deepStrictEqual(Object.keys(before.friends[0].shared[0]).sort(), ["code", "name", "term"]);

  const set = await setSettings(w.friends(), noor.id, { hiddenCourses: ["cis2400", "not a class", "CIS 2400"] });
  assert.deepStrictEqual(set, { visible: true, hiddenCourses: ["CIS 2400"] });

  const after = await listFriends(w.friends(), maya.id);
  assert.deepStrictEqual(after.friends[0].shared.map((s) => s.code), ["MATH 1400"]);
  assert.deepStrictEqual(await friendsInCourse(w.friends(), maya.id, { courseId: "c1" }), { friends: [] });
  assert.deepStrictEqual(await friendsInCourse(w.friends(), maya.id, { code: "cis-2400" }), { friends: [] });
  assert.strictEqual((await friendsInCourse(w.friends(), maya.id, { courseId: "c2" })).friends.length, 1);
  assert.deepStrictEqual(await tookCourses(w.friends(), maya.id, { codes: ["CIS 2400"] }), { courses: [] });
  const detail = await friendDetail(w.friends(), maya.id, { userId: noor.id });
  assert.deepStrictEqual(detail.sharedNow.map((s) => s.code), ["MATH 1400"]);
  assert.deepStrictEqual(detail.bothTook, []);

  // The caller's own hidden codes never stop the caller seeing friends; they only hide the caller.
  await setSettings(w.friends(), maya.id, { hiddenCourses: ["MATH 1400"] });
  assert.deepStrictEqual((await listFriends(w.friends(), maya.id)).friends[0].shared.map((s) => s.code), ["MATH 1400"]);
  assert.deepStrictEqual((await listFriends(w.friends(), noor.id)).friends[0].shared.map((s) => s.code), ["CIS 2400"]);
});

Deno.test("friends matching: a block removes both directions and survives a re-upload", async () => {
  const { w, maya, noor } = await pair();
  await befriend(w, maya, noor);
  assert.deepStrictEqual(await blockUser(w.friends(), maya.id, { userId: noor.id }), { ok: true });
  assert.deepStrictEqual(await listFriends(w.friends(), maya.id), EMPTY);
  assert.deepStrictEqual(await listFriends(w.friends(), noor.id), EMPTY);
  assert.strictEqual(w.store.matches.size, 0);
  assert.deepStrictEqual(await upload(w, maya, [noor]), EMPTY);
  assert.deepStrictEqual(await upload(w, noor, [maya]), EMPTY);
  assert.strictEqual(w.store.matches.size, 0);
  assert.deepStrictEqual(await listBlocked(w.friends(), maya.id), { blocked: [{ id: noor.id, firstName: "Noor", lastName: "Khan" }] });
  assert.deepStrictEqual(await listBlocked(w.friends(), noor.id), { blocked: [] });

  await unblockUser(w.friends(), maya.id, { userId: noor.id });
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  // Back to strangers who must check each other's names again, not friends.
  assert.strictEqual((await listFriends(w.friends(), maya.id)).candidates.length, 1);
  assert.deepStrictEqual((await listFriends(w.friends(), maya.id)).friends, []);
});

Deno.test("friends matching: a suspended profile vanishes", async () => {
  const { w, maya, noor } = await pair();
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  await befriend(w, maya, noor);
  await w.store.setSuspended(noor.id, w.at);
  assert.deepStrictEqual(await listFriends(w.friends(), maya.id), EMPTY);
  assert.deepStrictEqual(await upload(w, dana, [noor]), EMPTY);
  assert.strictEqual((await w.store.matchesFrom(dana.id)).length, 0);
  await w.store.setSuspended(noor.id, null);
  assert.strictEqual((await listFriends(w.friends(), maya.id)).friends.length, 1);
});

Deno.test("friends matching: a Canvas site that is not a class never shows", async () => {
  const { w, maya, noor } = await pair();
  await befriend(w, maya, noor);
  enroll(w, maya, "c1", "Penn Rowing Club");
  enroll(w, noor, "c1", "Penn Rowing Club");
  enroll(w, maya, "c2", "CIS 2400");
  enroll(w, noor, "c2", "cis2400");
  const list = await listFriends(w.friends(), maya.id);
  assert.deepStrictEqual(list.friends[0].shared.map((s) => s.code), ["CIS 2400"]);
  assert.deepStrictEqual(await friendsInCourse(w.friends(), maya.id, { courseId: "c1" }), { friends: [] });
  assert.deepStrictEqual((await friendDetail(w.friends(), maya.id, { userId: noor.id })).sharedNow.map((s) => s.code), ["CIS 2400"]);
  // A class not seen for more than 45 days is not current.
  w.advance(46 * 86_400_000);
  assert.deepStrictEqual((await listFriends(w.friends(), maya.id)).friends[0].shared, []);
});

Deno.test("friends matching: confirm, block and report of an arbitrary id change nothing and answer the same", async () => {
  const { w, maya } = await pair();
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  const snapshot = () => JSON.stringify([w.store.matches.size, w.store.blockRows.size, w.store.reports.length, w.store.boops.size]);
  const before = snapshot();
  const answers: string[] = [];
  for (const target of ["no-such-user", dana.id]) {
    answers.push(JSON.stringify(await decideMatch(w.friends(), maya.id, { userId: target }, "confirmed")));
    answers.push(JSON.stringify(await decideMatch(w.friends(), maya.id, { userId: target }, "rejected")));
    answers.push(JSON.stringify(await blockUser(w.friends(), maya.id, { userId: target })));
    answers.push(JSON.stringify(await reportUser(w.friends(), maya.id, { userId: target, reason: "other" })));
    answers.push(JSON.stringify(await unblockUser(w.friends(), maya.id, { userId: target })));
  }
  for (const a of answers) assert.strictEqual(a, '{"ok":true}');
  assert.strictEqual(snapshot(), before);
  // A plain 404, with no hint of whether the id exists, for a friend lookup.
  const e1 = await failure(friendDetail(w.friends(), maya.id, { userId: "no-such-user" }));
  const e2 = await failure(friendDetail(w.friends(), maya.id, { userId: dana.id }));
  assert.strictEqual(JSON.stringify({ s: e1.status, c: e1.code, m: e1.message }), JSON.stringify({ s: e2.status, c: e2.code, m: e2.message }));
});

Deno.test("friends matching: responses carry exactly the specified keys and nothing sensitive", async () => {
  const { w, maya, noor } = await pair();
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  await befriend(w, maya, noor);
  await upload(w, maya, [dana]);
  await upload(w, dana, [maya]);
  enroll(w, maya, "c1", "CIS 2400", "Programming", "fall 2026");
  enroll(w, noor, "c1", "CIS 2400", "Programming", "fall 2026");
  await putPastCourses(w.friends(), noor.id, { courses: [{ code: "CIS 2400", term: "Fall 2025" }, { code: "MATH 1400", term: "Spring 2025" }] });
  await putPastCourses(w.friends(), maya.id, { courses: [{ code: "MATH 1400", term: "Fall 2025" }] });
  await sendBoopTo(w.friends(), noor.id, { userId: maya.id, emoji: "🔥" });

  const list = await listFriends(w.friends(), maya.id);
  assert.deepStrictEqual(keys(list), ["boops", "candidates", "friends"]);
  assert.deepStrictEqual(keys(list.candidates[0]), ["firstName", "id", "lastName"]);
  assert.deepStrictEqual(keys(list.friends[0]), ["boop", "classYear", "firstName", "id", "lastName", "shared"]);
  assert.deepStrictEqual(keys(list.friends[0].shared[0]), ["code", "name", "term"]);
  assert.deepStrictEqual(keys(list.boops[0]), ["at", "emoji", "from"]);

  const course = await friendsInCourse(w.friends(), maya.id, { courseId: "c1" });
  assert.deepStrictEqual(keys(course), ["friends"]);
  assert.deepStrictEqual(keys(course.friends[0]), ["firstName", "id", "lastName"]);

  const took = await tookCourses(w.friends(), maya.id, { codes: ["CIS 2400", "MATH 1400"] });
  assert.deepStrictEqual(keys(took), ["courses"]);
  assert.deepStrictEqual(keys(took.courses[0]), ["code", "taking", "took"]);
  const cis = took.courses.find((c) => c.code === "CIS 2400")!;
  assert.deepStrictEqual(keys(cis.took[0]), ["firstName", "id", "lastName", "term"]);
  assert.strictEqual(cis.took[0].term, "fall 2025");
  assert.deepStrictEqual(keys(cis.taking[0]), ["firstName", "id", "lastName"]);

  const detail = await friendDetail(w.friends(), maya.id, { userId: noor.id });
  assert.deepStrictEqual(keys(detail), ["boop", "bothTook", "classYear", "firstName", "id", "lastName", "sharedNow", "tookYours"]);
  assert.deepStrictEqual(detail.tookYours, [{ code: "CIS 2400", term: "fall 2025" }]);
  assert.deepStrictEqual(detail.bothTook, [{ code: "MATH 1400", term: "spring 2025" }]);
  assert.strictEqual(detail.boop, "can_reply");

  const everything = JSON.stringify([list, course, took, detail]);
  for (const word of ["@", "email", "room", "section", "hmac", "phone"]) assert.ok(!everything.includes(word), word);
  assert.ok(!/[0-9a-f]{64}/.test(everything));
});

Deno.test("friends matching: took returns terms and respects hiding", async () => {
  const { w, maya, noor } = await pair();
  await befriend(w, maya, noor);
  await putPastCourses(w.friends(), noor.id, { courses: [{ code: "cis1200", term: "Fall 2024" }, { code: "CIS 1200", term: "Spring 2025" }] });
  enroll(w, noor, "c5", "CIS 1200");
  const out = await tookCourses(w.friends(), maya.id, { codes: ["cis 1200", "BIOL 1101", "junk"] });
  assert.strictEqual(out.courses.length, 1);
  assert.deepStrictEqual(out.courses[0].took.map((t) => t.term), ["fall 2024", "spring 2025"]);
  assert.strictEqual(out.courses[0].taking.length, 1);
  await setSettings(w.friends(), noor.id, { hiddenCourses: ["CIS 1200"] });
  assert.deepStrictEqual(await tookCourses(w.friends(), maya.id, { codes: ["CIS 1200"] }), { courses: [] });
  const tooMany = await failure(tookCourses(w.friends(), maya.id, { codes: Array.from({ length: 61 }, () => "CIS 1200") }));
  assert.strictEqual(tooMany.status, 400);
});

Deno.test("friends matching: more than 1000 hashes is a 400 and the call is rate limited", async () => {
  const { w, maya } = await pair();
  const err = await failure(matchContacts(w.friends(), maya.id, { hashes: Array.from({ length: 1001 }, () => "a".repeat(64)) }));
  assert.strictEqual(err.status, 400);
  assert.strictEqual(err.code, "bad_request");
  const ok = await matchContacts(w.friends(), maya.id, { hashes: Array.from({ length: 1000 }, () => "a".repeat(64)) });
  assert.deepStrictEqual(ok, EMPTY);
  // Invalid entries are dropped, not errors.
  assert.deepStrictEqual(await matchContacts(w.friends(), maya.id, { hashes: ["nope", 5, null, "A".repeat(64)] }), EMPTY);
  for (let i = 0; i < 10; i++) await matchContacts(w.friends(), maya.id, { hashes: [] });
  const limited = await failure(matchContacts(w.friends(), maya.id, { hashes: [] }));
  assert.strictEqual(limited.status, 429);
  assert.strictEqual(limited.code, "rate_limited");
});

Deno.test("friends matching: past courses need visibility and leave with it", async () => {
  const w = new World();
  const hidden = await onboard(w, "maya1", "Maya", "Rao", { visible: false });
  const refused = await failure(putPastCourses(w.friends(), hidden.id, { courses: [{ code: "CIS 1200", term: "fall 2025" }] }));
  assert.strictEqual(refused.status, 409);
  assert.strictEqual(refused.code, "not_visible");

  await setSettings(w.friends(), hidden.id, { visible: true });
  const many = Array.from({ length: 100 }, (_, i) => ({ code: `CIS ${1000 + i}`, term: "fall 2025" }));
  const stored = await putPastCourses(w.friends(), hidden.id, { courses: [...many, { code: "bad", term: "x" }, { code: "CIS 1000", term: "fall 2025" }] });
  assert.deepStrictEqual(stored, { stored: 80 });
  assert.strictEqual(w.store.past.get(hidden.id)!.length, 80);
  await setSettings(w.friends(), hidden.id, { visible: false });
  assert.strictEqual(w.store.past.has(hidden.id), false);
});

Deno.test("friends matching: visible needs a name and a number first", async () => {
  const w = new World();
  const nobody = await failure(setSettings(w.friends(), "user-x", { visible: true }));
  assert.strictEqual(nobody.code, "not_verified");
  assert.deepStrictEqual(await setSettings(w.friends(), "user-x", {}), { visible: false, hiddenCourses: [] });

  const maya = await verified(w, "maya1");
  const bare = await failure(setSettings(w.friends(), maya.id, { visible: true }));
  assert.strictEqual(bare.status, 409);
  assert.strictEqual(bare.code, "not_ready");
  await setupProfile(w, maya, { name: true, phone: false });
  assert.strictEqual((await failure(setSettings(w.friends(), maya.id, { visible: true }))).code, "not_ready");
  await setupProfile(w, maya, { name: false, phone: true });
  assert.deepStrictEqual(await setSettings(w.friends(), maya.id, { visible: true }), { visible: true, hiddenCourses: [] });
  assert.strictEqual((await failure(setSettings(w.friends(), maya.id, { visible: "yes" }))).status, 400);
});

Deno.test("friends matching: someone you rejected can still be blocked", async () => {
  const { w, maya, noor } = await pair();
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  await decideMatch(w.friends(), maya.id, { userId: noor.id }, "rejected");
  // Rejected: no longer a candidate, but the rows are still there.
  assert.deepStrictEqual(await listFriends(w.friends(), maya.id), EMPTY);
  assert.strictEqual(w.store.matches.size, 2);

  assert.deepStrictEqual(await blockUser(w.friends(), maya.id, { userId: noor.id }), { ok: true });
  assert.ok(w.store.blockRows.has(`${maya.id}>${noor.id}`));
  assert.strictEqual(w.store.matches.size, 0);
  assert.deepStrictEqual(await listBlocked(w.friends(), maya.id), { blocked: [{ id: noor.id, firstName: "Noor", lastName: "Khan" }] });
});

Deno.test("friends matching: someone you rejected can still be reported", async () => {
  const { w, maya, noor } = await pair();
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  await decideMatch(w.friends(), maya.id, { userId: noor.id }, "rejected");
  assert.deepStrictEqual(await reportUser(w.friends(), maya.id, { userId: noor.id, reason: "harassment" }), { ok: true });
  assert.strictEqual(w.store.reports.length, 1);
  assert.strictEqual(w.store.reports[0].reportedId, noor.id);
  assert.ok(w.store.blockRows.has(`${maya.id}>${noor.id}`));
  // Once blocked the rows are gone, and a second report still lands.
  assert.deepStrictEqual(await reportUser(w.friends(), maya.id, { userId: noor.id, reason: "other" }), { ok: true });
  assert.strictEqual(w.store.reports.length, 2);
});

Deno.test("friends matching: a row in either direction is enough to block, a stranger is still nothing", async () => {
  const { w, maya, noor } = await pair();
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  // Only Noor uploaded: the row is noor>maya and Maya has uploaded nothing.
  await upload(w, noor, [maya]);
  assert.ok(w.store.matches.has(`${noor.id}>${maya.id}`));
  assert.deepStrictEqual(await blockUser(w.friends(), maya.id, { userId: noor.id }), { ok: true });
  assert.ok(w.store.blockRows.has(`${maya.id}>${noor.id}`));
  assert.strictEqual(w.store.matches.size, 0);

  // Dana has no row with Maya in either direction: same answer, nothing stored.
  assert.deepStrictEqual(await blockUser(w.friends(), maya.id, { userId: dana.id }), { ok: true });
  assert.deepStrictEqual(await reportUser(w.friends(), maya.id, { userId: dana.id, reason: "other" }), { ok: true });
  assert.strictEqual(w.store.blockRows.size, 1);
  assert.strictEqual(w.store.reports.length, 0);
});

Deno.test("friends matching: nudge tells the earlier joiner to upload, until they do", async () => {
  const w = new World();
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await upload(w, noor, []);
  w.advance(1000);
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  await upload(w, maya, [noor]);
  assert.deepStrictEqual(await listFriends(w.friends(), noor.id), { ...EMPTY, nudge: true });
  // The uploader is not nudged by their own row.
  assert.deepStrictEqual(await listFriends(w.friends(), maya.id), EMPTY);
  await upload(w, noor, [maya]);
  assert.deepStrictEqual(keys(await listFriends(w.friends(), noor.id)), ["boops", "candidates", "friends"]);
});

Deno.test("friends matching: a one-sided contact nudges once, a later newcomer nudges again", async () => {
  const w = new World();
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const nudged = async () => (await listFriends(w.friends(), noor.id)).nudge === true;
  // Maya has Noor's number; Noor does not have Maya's.
  await upload(w, maya, [noor]);
  assert.strictEqual(await nudged(), true);
  w.advance(1000);
  await upload(w, noor, []);
  assert.strictEqual(await nudged(), false);
  // Maya's next upload keeps the old row's time, so it stays quiet.
  w.advance(3_600_000);
  await upload(w, maya, [noor]);
  assert.strictEqual(await nudged(), false);
  w.advance(1000);
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  await upload(w, dana, [noor]);
  assert.strictEqual(await nudged(), true);
});

Deno.test("friends matching: no nudge for a blocked pair, an inactive uploader or a caller without standing", async () => {
  const waiting = async () => {
    const p = await pair();
    await upload(p.w, p.maya, [p.noor]);
    return p;
  };
  const none = async (w: World, id: string) => assert.ok(!("nudge" in (await listFriends(w.friends(), id))));

  for (const blocker of ["maya", "noor"] as const) {
    const p = await waiting();
    const other = blocker === "maya" ? p.noor : p.maya;
    await p.w.store.addBlock(p[blocker].id, other.id, p.w.at);
    await none(p.w, p.noor.id);
  }

  const suspendedUploader = await waiting();
  await suspendedUploader.w.store.setSuspended(suspendedUploader.maya.id, suspendedUploader.w.at);
  await none(suspendedUploader.w, suspendedUploader.noor.id);

  const hiddenUploader = await waiting();
  await setSettings(hiddenUploader.w.friends(), hiddenUploader.maya.id, { visible: false });
  await none(hiddenUploader.w, hiddenUploader.noor.id);

  const suspendedCaller = await waiting();
  await suspendedCaller.w.store.setSuspended(suspendedCaller.noor.id, suspendedCaller.w.at);
  await none(suspendedCaller.w, suspendedCaller.noor.id);

  await none(suspendedCaller.w, "user-nobody");
});

// "is this them?" (the phone asks where the names disagree) leaves one side
// undecided for as long as the student takes, and the server needs nothing
// new for it: the confirmed side sees no one until the other row is decided.
Deno.test("friends matching: a side left undecided for days can still confirm, or reject and reveal nothing", async () => {
  for (const decision of ["confirmed", "rejected"] as const) {
    const { w, maya, noor } = await pair();
    await upload(w, maya, [noor]);
    await upload(w, noor, [maya]);
    await confirm(w, maya, noor);
    const waiting = await listFriends(w.friends(), maya.id);
    assert.deepStrictEqual(waiting, EMPTY);
    w.advance(10 * 86_400_000);
    // The undecided side is still asked, and a fresh upload still tags it.
    const again = await upload(w, noor, [maya]);
    assert.strictEqual(again.candidates[0].hash, maya.hash);
    assert.deepStrictEqual(await listFriends(w.friends(), maya.id), EMPTY);
    await decideMatch(w.friends(), noor.id, { userId: maya.id }, decision);
    const mine = await listFriends(w.friends(), maya.id);
    const theirs = await listFriends(w.friends(), noor.id);
    if (decision === "confirmed") {
      assert.deepStrictEqual(mine.friends.map((f) => f.id), [noor.id]);
      assert.deepStrictEqual(theirs.friends.map((f) => f.id), [maya.id]);
    } else {
      assert.deepStrictEqual(mine, waiting);
      assert.deepStrictEqual(theirs, EMPTY);
    }
  }
});
