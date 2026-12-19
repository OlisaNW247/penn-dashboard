// Boops, push, blocks and reports (docs/FRIENDS_BACKEND.md): whose turn it
// is, who may be booped, the daily cap, that a push never fails a boop, and
// that three different reporters (not three reports) suspend a profile.
import { strict as assert } from "node:assert";
import {
  blockUser,
  boopsSeen,
  deletePushTokenFor,
  listBlocked,
  listFriends,
  putPushToken,
  reportUser,
  sendBoopTo,
} from "../supabase/functions/_shared/friends.ts";
import { befriend, failure, keys, onboard, upload, type U, World } from "./support/friendsHarness.ts";

const TOKEN = "ab".repeat(32);

async function pair(): Promise<{ w: World; maya: U; noor: U }> {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await befriend(w, maya, noor);
  return { w, maya, noor };
}

Deno.test("friends boops: send, wait, boop back, then the first can send again", async () => {
  const { w, maya, noor } = await pair();
  assert.deepStrictEqual(await sendBoopTo(w.friends(), maya.id, { userId: noor.id, emoji: "👋" }), { sent: true });
  const waiting = await failure(sendBoopTo(w.friends(), maya.id, { userId: noor.id, emoji: "🔥" }));
  assert.strictEqual(waiting.status, 409);
  assert.strictEqual(waiting.code, "waiting");

  assert.strictEqual((await listFriends(w.friends(), maya.id)).friends[0].boop, "waiting");
  const noorList = await listFriends(w.friends(), noor.id);
  assert.strictEqual(noorList.friends[0].boop, "can_reply");
  assert.deepStrictEqual(noorList.boops, [{ from: maya.id, emoji: "👋", at: w.at.toISOString() }]);
  assert.deepStrictEqual(keys(noorList.boops[0]), ["at", "emoji", "from"]);
  // The sender's own list never shows their own boop as incoming.
  assert.deepStrictEqual((await listFriends(w.friends(), maya.id)).boops, []);

  assert.deepStrictEqual(await sendBoopTo(w.friends(), noor.id, { userId: maya.id, emoji: "🫶" }), { sent: true });
  assert.strictEqual((await listFriends(w.friends(), maya.id)).friends[0].boop, "can_reply");
  assert.deepStrictEqual(await sendBoopTo(w.friends(), maya.id, { userId: noor.id, emoji: "☕" }), { sent: true });
  assert.strictEqual(w.store.boops.size, 1);
});

Deno.test("friends boops: only a friend can be booped", async () => {
  const { w, maya, noor } = await pair();
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  const eli = await onboard(w, "eli1", "Eli", "Park");
  await upload(w, maya, [eli]);
  await upload(w, eli, [maya]);

  const stranger = await failure(sendBoopTo(w.friends(), maya.id, { userId: dana.id, emoji: "👋" }));
  assert.strictEqual(stranger.status, 404);
  assert.strictEqual(stranger.code, "not_found");
  // A candidate who has not been confirmed is not a friend yet.
  assert.strictEqual((await failure(sendBoopTo(w.friends(), maya.id, { userId: eli.id, emoji: "👋" }))).status, 404);
  assert.strictEqual((await failure(sendBoopTo(w.friends(), maya.id, { userId: "no-such-user", emoji: "👋" }))).status, 404);

  await blockUser(w.friends(), maya.id, { userId: noor.id });
  assert.strictEqual((await failure(sendBoopTo(w.friends(), maya.id, { userId: noor.id, emoji: "👋" }))).status, 404);
  assert.strictEqual((await failure(sendBoopTo(w.friends(), noor.id, { userId: maya.id, emoji: "👋" }))).status, 404);
  assert.strictEqual(w.store.boops.size, 0);
});

Deno.test("friends boops: an emoji outside the list is a 400", async () => {
  const { w, maya, noor } = await pair();
  for (const emoji of ["😀", "👋️", "", "👋👋", 5, null, undefined]) {
    const err = await failure(sendBoopTo(w.friends(), maya.id, { userId: noor.id, emoji }));
    assert.strictEqual(err.status, 400);
  }
  assert.strictEqual(w.store.boops.size, 0);
});

Deno.test("friends boops: the daily cap answers 429 on the 31st", async () => {
  const { w, maya, noor } = await pair();
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  await befriend(w, maya, dana);
  // 29 boops already counted today; the 30th goes through, the next is refused.
  for (let i = 0; i < 29; i++) assert.strictEqual(await w.store.rateCheck(`boop:${maya.id}`, 30, 86400), true);
  assert.deepStrictEqual(await sendBoopTo(w.friends(), maya.id, { userId: noor.id, emoji: "👋" }), { sent: true });
  const capped = await failure(sendBoopTo(w.friends(), maya.id, { userId: dana.id, emoji: "👋" }));
  assert.strictEqual(capped.status, 429);
  assert.strictEqual(capped.code, "boop_cap");
  assert.strictEqual(w.store.boops.size, 1);
  // Tomorrow the window has rolled.
  w.advance(86_400_000 + 1000);
  assert.deepStrictEqual(await sendBoopTo(w.friends(), maya.id, { userId: dana.id, emoji: "👋" }), { sent: true });
});

Deno.test("friends boops: pending boops are listed until boops_seen", async () => {
  const { w, maya, noor } = await pair();
  await sendBoopTo(w.friends(), maya.id, { userId: noor.id, emoji: "📚" });
  assert.strictEqual((await listFriends(w.friends(), noor.id)).boops.length, 1);
  assert.deepStrictEqual(await boopsSeen(w.friends(), noor.id, { userIds: [maya.id] }), { ok: true });
  const after = await listFriends(w.friends(), noor.id);
  assert.deepStrictEqual(after.boops, []);
  // Seen does not hand the turn back: it is still the receiver's to reply.
  assert.strictEqual(after.friends[0].boop, "can_reply");
  // Marking the wrong direction changes nothing.
  assert.deepStrictEqual(await boopsSeen(w.friends(), maya.id, { userIds: [noor.id] }), { ok: true });
});

Deno.test("friends boops: a push goes only when the flag is on, and never fails the boop", async () => {
  // Flag off: a registered token is never used.
  const off = await pair();
  await putPushToken(off.w.friends(), off.noor.id, { token: TOKEN, environment: "development" });
  await sendBoopTo(off.w.friends(), off.maya.id, { userId: off.noor.id, emoji: "👋" });
  assert.strictEqual(off.w.push.calls.length, 0);

  // Flag on: one push to the receiver's token, with the sender's first name.
  const on = await pair();
  on.w.pushEnabled = true;
  await putPushToken(on.w.friends(), on.noor.id, { token: TOKEN, environment: "development" });
  assert.deepStrictEqual(await sendBoopTo(on.w.friends(), on.maya.id, { userId: on.noor.id, emoji: "👋" }), { sent: true });
  assert.strictEqual(on.w.push.calls.length, 1);
  assert.strictEqual(on.w.push.calls[0].body, "Maya booped you 👋");
  assert.deepStrictEqual(on.w.push.calls[0].tokens.map((t) => t.token), [TOKEN]);

  // No token registered: nothing to send and no error.
  const none = await pair();
  none.w.pushEnabled = true;
  await sendBoopTo(none.w.friends(), none.maya.id, { userId: none.noor.id, emoji: "👋" });
  assert.strictEqual(none.w.push.calls.length, 0);

  // A push failure does not fail the boop; the row is stored.
  const down = await pair();
  down.w.pushEnabled = true;
  down.w.push.fail = true;
  await putPushToken(down.w.friends(), down.noor.id, { token: TOKEN, environment: "production" });
  assert.deepStrictEqual(await sendBoopTo(down.w.friends(), down.maya.id, { userId: down.noor.id, emoji: "👋" }), { sent: true });
  assert.strictEqual(down.w.store.boops.size, 1);

  // A token Apple calls gone is deleted.
  const gone = await pair();
  gone.w.pushEnabled = true;
  gone.w.push.goneTokens = [TOKEN];
  await putPushToken(gone.w.friends(), gone.noor.id, { token: TOKEN, environment: "production" });
  await sendBoopTo(gone.w.friends(), gone.maya.id, { userId: gone.noor.id, emoji: "👋" });
  assert.strictEqual(gone.w.store.tokens.size, 0);
});

Deno.test("friends boops: push tokens are validated and only the owner deletes one", async () => {
  const { w, maya, noor } = await pair();
  for (const token of ["short", "zz".repeat(32), "ab".repeat(101), 5]) {
    assert.strictEqual((await failure(putPushToken(w.friends(), maya.id, { token, environment: "production" }))).status, 400);
  }
  assert.strictEqual((await failure(putPushToken(w.friends(), maya.id, { token: TOKEN, environment: "sandbox" }))).status, 400);
  await putPushToken(w.friends(), maya.id, { token: TOKEN, environment: "production" });
  assert.deepStrictEqual(await deletePushTokenFor(w.friends(), noor.id, { token: TOKEN }), { ok: true });
  assert.strictEqual(w.store.tokens.size, 1);
  assert.deepStrictEqual(await deletePushTokenFor(w.friends(), maya.id, { token: TOKEN }), { ok: true });
  assert.strictEqual(w.store.tokens.size, 0);
  // A token moves to its newest owner.
  await putPushToken(w.friends(), maya.id, { token: TOKEN, environment: "production" });
  await putPushToken(w.friends(), noor.id, { token: TOKEN, environment: "production" });
  assert.strictEqual(w.store.tokens.get(TOKEN)!.userId, noor.id);
});

Deno.test("friends boops: three distinct reporters suspend, two do not, and a report also blocks", async () => {
  const w = new World();
  const target = await onboard(w, "target1", "Tara", "Gill");
  const reporters: U[] = [];
  for (const label of ["rep1", "rep2", "rep3"]) {
    const r = await onboard(w, label, "Rae", "Fox");
    await befriend(w, r, target);
    reporters.push(r);
  }
  const suspended = () => w.store.profiles.get(target.id)!.suspendedAt;

  assert.deepStrictEqual(await reportUser(w.friends(), reporters[0].id, { userId: target.id, reason: "harassment", note: "  rude  " }), { ok: true });
  assert.strictEqual(w.store.reports.length, 1);
  assert.strictEqual(w.store.reports[0].note, "rude");
  assert.strictEqual(w.store.reports[0].reason, "harassment");
  // The report also blocked: they are gone from the reporter's list and listed as blocked.
  assert.strictEqual((await listFriends(w.friends(), reporters[0].id)).friends.length, 0);
  assert.strictEqual((await listBlocked(w.friends(), reporters[0].id)).blocked.length, 1);
  assert.strictEqual(suspended(), null);

  // The same person again is not a new reporter.
  await reportUser(w.friends(), reporters[0].id, { userId: target.id, reason: "other" });
  assert.strictEqual(w.store.reports.length, 2);
  assert.strictEqual(suspended(), null);

  await reportUser(w.friends(), reporters[1].id, { userId: target.id, reason: "impersonation" });
  assert.strictEqual(suspended(), null);
  await reportUser(w.friends(), reporters[2].id, { userId: target.id, reason: "not_a_student" });
  assert.strictEqual(suspended()!.getTime(), w.at.getTime());
});

Deno.test("friends boops: reports outside the week do not count, and bad input is refused", async () => {
  const w = new World();
  const target = await onboard(w, "target1", "Tara", "Gill");
  const a = await onboard(w, "rep1", "Rae", "Fox");
  const b = await onboard(w, "rep2", "Ray", "Fox");
  const c = await onboard(w, "rep3", "Rue", "Fox");
  for (const r of [a, b, c]) await befriend(w, r, target);
  await reportUser(w.friends(), a.id, { userId: target.id, reason: "other" });
  w.advance(8 * 86_400_000);
  await reportUser(w.friends(), b.id, { userId: target.id, reason: "other" });
  await reportUser(w.friends(), c.id, { userId: target.id, reason: "other" });
  // a's report is 8 days old: only two distinct reporters inside the week.
  assert.strictEqual(w.store.profiles.get(target.id)!.suspendedAt, null);

  const x = await onboard(w, "rep4", "Rex", "Fox");
  await befriend(w, x, target);
  assert.strictEqual((await failure(reportUser(w.friends(), x.id, { userId: target.id, reason: "rude" }))).status, 400);
  assert.strictEqual((await failure(reportUser(w.friends(), x.id, { userId: target.id, reason: "other", note: "x".repeat(501) }))).status, 400);
  assert.strictEqual((await failure(reportUser(w.friends(), x.id, { userId: target.id, reason: "other", note: 5 }))).status, 400);
  assert.strictEqual(w.store.reports.length, 3);
});

Deno.test("friends boops: ten reports a day, then 429", async () => {
  const { w, maya } = await pair();
  for (let i = 0; i < 10; i++) await reportUser(w.friends(), maya.id, { userId: "no-such-user", reason: "other" });
  const err = await failure(reportUser(w.friends(), maya.id, { userId: "no-such-user", reason: "other" }));
  assert.strictEqual(err.status, 429);
  assert.strictEqual(err.code, "rate_limited");
});
