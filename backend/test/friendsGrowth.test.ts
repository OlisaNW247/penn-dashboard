// Growth additions (docs/FRIENDS_BACKEND.md): the locked counts a hidden
// caller sees, and the one push when a pair becomes mutually confirmed.
import { strict as assert } from "node:assert";
import { blockUser, listFriends, matchContacts, putPushToken, setSettings } from "../supabase/functions/_shared/friends.ts";
import { befriend, confirm, keys, onboard, upload, type U, World } from "./support/friendsHarness.ts";

const TOKEN = "cd".repeat(32);

function enroll(w: World, who: U, courseId: string, code: string) {
  w.store.setEnrollment(who.id, courseId, code, "A class", "fall 2026", w.at);
}

/** Maya plus five people she is friends with, all in CIS 2400 and MATH 1400 with her. */
async function crowd() {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const people: Record<string, U> = {};
  for (const [label, first] of [["noor1", "Noor"], ["dana1", "Dana"], ["eli1", "Eli"], ["fay1", "Fay"], ["gus1", "Gus"]]) {
    people[first] = await onboard(w, label, first, "Lee");
    await befriend(w, maya, people[first]);
  }
  for (const u of [maya, ...Object.values(people)]) {
    enroll(w, u, "c1", "CIS 2400");
    enroll(w, u, "c2", "MATH 1400");
  }
  return { w, maya, ...people } as { w: World; maya: U; Noor: U; Dana: U; Eli: U; Fay: U; Gus: U };
}

Deno.test("friends growth: a visible caller never gets locked", async () => {
  const { w, maya } = await crowd();
  const list = await listFriends(w.friends(), maya.id);
  assert.deepStrictEqual(keys(list), ["boops", "candidates", "friends"]);
  const match = await matchContacts(w.friends(), maya.id, { hashes: [] });
  assert.deepStrictEqual(keys(match), ["boops", "candidates", "friends"]);
});

Deno.test("friends growth: a hidden caller gets counts per class and nothing else", async () => {
  const { w, maya, Dana, Eli, Fay, Gus } = await crowd();
  await blockUser(w.friends(), maya.id, { userId: Dana.id });
  await setSettings(w.friends(), Eli.id, { visible: false });
  await setSettings(w.friends(), Fay.id, { hiddenCourses: ["CIS 2400"] });
  await w.store.setSuspended(Gus.id, w.at);
  await setSettings(w.friends(), maya.id, { visible: false });

  for (const answer of [await listFriends(w.friends(), maya.id), await matchContacts(w.friends(), maya.id, { hashes: [] })]) {
    assert.deepStrictEqual(keys(answer), ["boops", "candidates", "friends", "locked"]);
    assert.deepStrictEqual(answer.friends, []);
    assert.deepStrictEqual(answer.candidates, []);
    assert.deepStrictEqual(answer.boops, []);
    // Noor counts in both classes, Fay only in MATH (she hid CIS); the blocked,
    // hidden and suspended friends count nowhere.
    assert.deepStrictEqual(answer.locked, { "CIS 2400": 1, "MATH 1400": 2 });
    assert.deepStrictEqual(keys(answer.locked), ["CIS 2400", "MATH 1400"]);
    const text = JSON.stringify(answer);
    for (const id of ["user-noor1", "user-fay1", "Noor", "Fay"]) assert.ok(!text.includes(id));
  }
});

Deno.test("friends growth: no key when there is nothing to count, for no profile or a suspended caller", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao", { visible: false });
  assert.deepStrictEqual(keys(await listFriends(w.friends(), maya.id)), ["boops", "candidates", "friends"]);
  assert.deepStrictEqual(keys(await listFriends(w.friends(), "user-nobody")), ["boops", "candidates", "friends"]);

  const c = await crowd();
  await setSettings(c.w.friends(), c.maya.id, { visible: false });
  await c.w.store.setSuspended(c.maya.id, c.w.at);
  assert.deepStrictEqual(keys(await listFriends(c.w.friends(), c.maya.id)), ["boops", "candidates", "friends"]);
});

async function readyPair(enabled: boolean) {
  const w = new World();
  w.pushEnabled = enabled;
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await putPushToken(w.friends(), maya.id, { token: TOKEN, environment: "development" });
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  return { w, maya, noor };
}

Deno.test("friends growth: the joined push goes once, to the first confirmer, when the pair completes", async () => {
  const { w, maya, noor } = await readyPair(true);
  await confirm(w, maya, noor);
  assert.strictEqual(w.push.calls.length, 0);
  await confirm(w, noor, maya);
  assert.strictEqual(w.push.calls.length, 1);
  assert.strictEqual(w.push.calls[0].kind, "friend_joined");
  assert.strictEqual(w.push.calls[0].body, "Noor is now your friend on smooth");
  assert.deepStrictEqual(w.push.calls[0].tokens.map((t) => t.token), [TOKEN]);
  // Repeat confirms from either side never send again.
  await confirm(w, noor, maya);
  await confirm(w, maya, noor);
  assert.strictEqual(w.push.calls.length, 1);
});

Deno.test("friends growth: no joined push when pushes are off, and a failing push does not fail the confirm", async () => {
  const off = await readyPair(false);
  await confirm(off.w, off.maya, off.noor);
  await confirm(off.w, off.noor, off.maya);
  assert.strictEqual(off.w.push.calls.length, 0);

  const down = await readyPair(true);
  down.w.push.fail = true;
  await confirm(down.w, down.maya, down.noor);
  assert.deepStrictEqual(await confirm(down.w, down.noor, down.maya), { ok: true });
  assert.strictEqual((await listFriends(down.w.friends(), down.maya.id)).friends.length, 1);
});
