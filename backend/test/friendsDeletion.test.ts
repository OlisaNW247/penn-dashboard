// Leaving, and deleting the account (docs/FRIENDS_BACKEND.md): everything
// that names the user goes, on BOTH sides, so nothing of theirs outlives them
// in someone else's list. The memory store does the same cascade Postgres
// does with `on delete cascade`; the SQL test pins the real one.
import { strict as assert } from "node:assert";
import {
  blockUser,
  checkEmailCode,
  leaveFriends,
  listBlocked,
  listFriends,
  putPastCourses,
  putPushToken,
  reportUser,
  sendBoopTo,
  sendEmailCode,
  setProfile,
  setSettings,
} from "../supabase/functions/_shared/friends.ts";
import type { MemoryFriendsStore } from "../supabase/functions/_shared/friendsStoreMemory.ts";
import { befriend, CODE, DAY, onboard, type U, upload, World } from "./support/friendsHarness.ts";

/** Every stored row that names the user, on either side. */
function rowsAbout(store: MemoryFriendsStore, id: string): number {
  let n = 0;
  if (store.profiles.has(id)) n++;
  if (store.codes.has(id)) n++;
  if (store.hidden.has(id)) n++;
  if (store.past.has(id)) n++;
  for (const m of store.matches.values()) if (m.userId === id || m.otherId === id) n++;
  for (const b of store.blockRows.values()) if (b.userId === id || b.blockedId === id) n++;
  for (const b of store.boops.values()) if (b.userLo === id || b.userHi === id) n++;
  for (const r of store.reports) if (r.reporterId === id || r.reportedId === id) n++;
  for (const t of store.tokens.values()) if (t.userId === id) n++;
  return n;
}

async function build(w: World): Promise<{ a: U; b: U; c: U; d: U }> {
  const a = await onboard(w, "maya1", "Maya", "Rao");
  const b = await onboard(w, "noor1", "Noor", "Khan");
  const c = await onboard(w, "dana1", "Dana", "Lee");
  const d = await onboard(w, "eli1", "Eli", "Park");
  // b is a's friend, with a boop between them.
  await befriend(w, a, b);
  await sendBoopTo(w.friends(), a.id, { userId: b.id, emoji: "👋" });
  // c blocked a: a block row OTHER than a's own.
  await upload(w, a, [c]);
  await upload(w, c, [a]);
  await blockUser(w.friends(), c.id, { userId: a.id });
  // d reported a: a report row and a block row from d.
  await upload(w, a, [d]);
  await upload(w, d, [a]);
  await reportUser(w.friends(), d.id, { userId: a.id, reason: "other", note: "hmm" });
  // a's own leftovers.
  await putPushToken(w.friends(), a.id, { token: "cd".repeat(32), environment: "production" });
  await putPastCourses(w.friends(), a.id, { courses: [{ code: "CIS 1200", term: "fall 2025" }] });
  await setSettings(w.friends(), a.id, { hiddenCourses: ["CIS 2400"] });
  w.store.setEnrollment(a.id, "c1", "CIS 2400", "Programming", "fall 2026", w.at);
  // A pending code for a (a resend to the same address).
  await sendEmailCode(w.verify(), a.id, { email: a.email });
  return { a, b, c, d };
}

function assertSetUp(w: World, a: U, b: U, c: U, d: U): void {
  assert.ok(w.store.matches.has(`${a.id}>${b.id}`) && w.store.matches.has(`${b.id}>${a.id}`));
  assert.ok(w.store.blockRows.has(`${c.id}>${a.id}`));
  assert.ok(w.store.blockRows.has(`${d.id}>${a.id}`));
  assert.strictEqual(w.store.boops.size, 1);
  assert.strictEqual(w.store.reports.length, 1);
  assert.strictEqual(w.store.tokens.size, 1);
  assert.ok(w.store.codes.has(a.id));
  assert.ok(rowsAbout(w.store, a.id) > 8);
}

function assertGone(w: World, a: U, b: U, c: U, d: U): Promise<void> {
  assert.strictEqual(rowsAbout(w.store, a.id), 0);
  // Other people's own profiles are untouched, and so is everything not about a.
  for (const other of [b, c, d]) assert.ok(w.store.profiles.has(other.id));
  assert.strictEqual(w.store.blockRows.size, 0);
  assert.strictEqual(w.store.boops.size, 0);
  assert.strictEqual(w.store.reports.length, 0);
  return listFriends(w.friends(), b.id).then((list) => {
    assert.deepStrictEqual(list, { candidates: [], friends: [], boops: [] });
  });
}

Deno.test("friends deletion: leave removes the profile and every row about the user on either side", async () => {
  const w = new World();
  const { a, b, c, d } = await build(w);
  assertSetUp(w, a, b, c, d);
  assert.strictEqual((await listFriends(w.friends(), b.id)).friends.length, 1);

  assert.deepStrictEqual(await leaveFriends(w.store, a.id), { left: true });
  await assertGone(w, a, b, c, d);
  // Leaving twice is not an error.
  assert.deepStrictEqual(await leaveFriends(w.store, a.id), { left: true });
  // A left user is not active: their own list is empty.
  assert.deepStrictEqual(await listFriends(w.friends(), a.id), { candidates: [], friends: [], boops: [] });
});

Deno.test("friends deletion: deleting the auth user does the same", async () => {
  const w = new World();
  const { a, b, c, d } = await build(w);
  assertSetUp(w, a, b, c, d);
  w.store.removeUser(a.id);
  await assertGone(w, a, b, c, d);
  assert.strictEqual(w.store.enrollments.some((e) => e.userId === a.id), false);
});

// A student who calls leave and verifies the same mailbox again from a new
// anonymous account (what a reinstall looks like) must not come back cleaner
// than they went: suspensions and blocks are remembered by mailbox key.
async function comeBack(w: World, who: U, newId: string): Promise<U> {
  await sendEmailCode(w.verify(), newId, { email: who.email });
  await checkEmailCode(w.verify(), newId, { email: who.email, code: CODE });
  await setProfile(w.friends(), newId, { firstName: "Back", lastName: "Again", phoneHash: who.hash });
  await setSettings(w.friends(), newId, { visible: true });
  return { ...who, id: newId };
}

Deno.test("friends deletion: a suspended user who leaves and verifies again is still suspended and found by nobody", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await w.store.setSuspended(noor.id, w.at);
  await leaveFriends(w.store, noor.id);
  assert.strictEqual(w.store.tombstones.size, 1);

  const back = await comeBack(w, noor, "user-noor-new");
  assert.notStrictEqual(w.store.profiles.get(back.id)!.suspendedAt, null);
  assert.strictEqual(w.store.tombstones.size, 1);
  // Nobody finds them and they find nobody.
  assert.deepStrictEqual(await upload(w, maya, [back]), { candidates: [], friends: [], boops: [] });
  assert.deepStrictEqual(await upload(w, back, [maya]), { candidates: [], friends: [], boops: [] });
  assert.strictEqual((await w.store.matchesFrom(maya.id)).length, 0);

  // Leaving again changes nothing: still remembered.
  await leaveFriends(w.store, back.id);
  const again = await comeBack(w, noor, "user-noor-third");
  assert.notStrictEqual(w.store.profiles.get(again.id)!.suspendedAt, null);
});

Deno.test("friends deletion: a blocked user who leaves and verifies again is still blocked, on both sides", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  await blockUser(w.friends(), maya.id, { userId: noor.id });

  await leaveFriends(w.store, noor.id);
  assert.strictEqual(w.store.blockRows.size, 0);
  assert.strictEqual(w.store.blockTombstones.size, 1);

  const back = await comeBack(w, noor, "user-noor-new");
  assert.ok(w.store.blockRows.has(`${maya.id}>${back.id}`));
  assert.strictEqual(w.store.blockTombstones.size, 0);
  assert.deepStrictEqual(await upload(w, maya, [back]), { candidates: [], friends: [], boops: [] });
  assert.deepStrictEqual(await upload(w, back, [maya]), { candidates: [], friends: [], boops: [] });
  assert.strictEqual(w.store.matches.size, 0);
  assert.strictEqual((await listBlocked(w.friends(), maya.id)).blocked.length, 1);
});

Deno.test("friends deletion: a blocker who leaves and returns gets the block back", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  await blockUser(w.friends(), maya.id, { userId: noor.id });

  await leaveFriends(w.store, maya.id);
  assert.strictEqual(w.store.blockRows.size, 0);
  const back = await comeBack(w, maya, "user-maya-new");
  assert.ok(w.store.blockRows.has(`${back.id}>${noor.id}`));
  assert.deepStrictEqual(await upload(w, back, [noor]), { candidates: [], friends: [], boops: [] });
  assert.deepStrictEqual(await upload(w, noor, [back]), { candidates: [], friends: [], boops: [] });
});

Deno.test("friends deletion: when both sides leave, the block waits for whoever returns second", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  await blockUser(w.friends(), maya.id, { userId: noor.id });
  await leaveFriends(w.store, maya.id);
  await leaveFriends(w.store, noor.id);
  assert.strictEqual(w.store.blockTombstones.size, 1);
  const a = await comeBack(w, maya, "user-maya-new");
  assert.strictEqual(w.store.blockRows.size, 0);
  const b = await comeBack(w, noor, "user-noor-new");
  assert.ok(w.store.blockRows.has(`${a.id}>${b.id}`));
  assert.strictEqual(w.store.blockTombstones.size, 0);
});

Deno.test("friends deletion: leaving removes the user's rate rows, and the sweep ages tombstones out after two years", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await upload(w, maya, [noor]);
  assert.ok([...w.store.rates.keys()].some((k) => k.endsWith(`:${maya.id}`)));
  await leaveFriends(w.store, maya.id);
  assert.strictEqual([...w.store.rates.keys()].some((k) => k.endsWith(`:${maya.id}`)), false);
  assert.ok([...w.store.rates.keys()].some((k) => k.endsWith(`:${noor.id}`)));

  await w.store.setSuspended(noor.id, w.at);
  await leaveFriends(w.store, noor.id);
  assert.strictEqual(w.store.tombstones.size, 1);
  w.advance(400 * DAY);
  await w.store.sweep(w.at, new Date(w.at.getTime() - 90 * DAY));
  assert.strictEqual(w.store.tombstones.size, 1);
  w.advance(400 * DAY);
  await w.store.sweep(w.at, new Date(w.at.getTime() - 90 * DAY));
  assert.strictEqual(w.store.tombstones.size, 0);
});
