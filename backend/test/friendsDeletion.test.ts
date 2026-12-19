// Leaving, and deleting the account (docs/FRIENDS_BACKEND.md): everything
// that names the user goes, on BOTH sides, so nothing of theirs outlives them
// in someone else's list. The memory store does the same cascade Postgres
// does with `on delete cascade`; the SQL test pins the real one.
import { strict as assert } from "node:assert";
import {
  blockUser,
  leaveFriends,
  listFriends,
  putPastCourses,
  putPushToken,
  reportUser,
  sendBoopTo,
  sendEmailCode,
  setSettings,
} from "../supabase/functions/_shared/friends.ts";
import type { MemoryFriendsStore } from "../supabase/functions/_shared/friendsStoreMemory.ts";
import { befriend, onboard, type U, upload, World } from "./support/friendsHarness.ts";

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
