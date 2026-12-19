// Penn email verification and the profile rules (docs/FRIENDS_BACKEND.md):
// who counts as a Penn address, how a code lives and dies, that every failure
// looks the same, that nothing reveals whether an address or a number is
// already taken, and the name lock. Everything runs against the memory store
// with a clock the test moves by hand.
import { strict as assert } from "node:assert";
import {
  canonicalEmail,
  checkEmailCode,
  emailKeyOf,
  leaveFriends,
  listFriends,
  makeHmac,
  normalizeEmail,
  sendEmailCode,
  setProfile,
  setSettings,
  statusOf,
} from "../supabase/functions/_shared/friends.ts";
import type { HttpError } from "../supabase/functions/_shared/http.ts";
import { befriend, CODE, DAY, failure, onboard, PEPPER, phoneHashOf, START, upload, verified, World } from "./support/friendsHarness.ts";

const shape = (e: HttpError) => JSON.stringify({ status: e.status, code: e.code, message: e.message });

Deno.test("friends identity: the email table", () => {
  const table: Array<[unknown, string | null]> = [
    ["maya1@upenn.edu", "maya1@upenn.edu"],
    ["  Maya1@UPENN.edu ", "maya1@upenn.edu"],
    ["a@seas.upenn.edu", "a@seas.upenn.edu"],
    ["a@sas.upenn.edu", "a@sas.upenn.edu"],
    ["a@wharton.upenn.edu", "a@wharton.upenn.edu"],
    ["a@nursing.upenn.edu", "a@nursing.upenn.edu"],
    ["a@design.upenn.edu", "a@design.upenn.edu"],
    ["a.b-c_d@upenn.edu", "a.b-c_d@upenn.edu"],
    ["a@alumni.upenn.edu", null],
    ["a@gmail.com", null],
    ["a@upenn.edu.evil.com", null],
    ["a@evilupenn.edu", null],
    ["a@sub.seas.upenn.edu", null],
    ["a@@upenn.edu", null],
    ["a@b@upenn.edu", null],
    ["@upenn.edu", null],
    ["-a@upenn.edu", null],
    ["a b@upenn.edu", null],
    ["a+tag@upenn.edu", null],
    ["", null],
    ["upenn.edu", null],
    [42, null],
    [null, null],
    ["a".repeat(64) + "@upenn.edu", "a".repeat(64) + "@upenn.edu"],
    ["a".repeat(65) + "@upenn.edu", null],
  ];
  for (const [raw, expected] of table) assert.strictEqual(normalizeEmail(raw), expected, String(raw));
});

Deno.test("friends identity: send refuses a non-Penn address and sends nothing", async () => {
  const w = new World();
  const err = await failure(sendEmailCode(w.verify(), "user-a", { email: "a@gmail.com" }));
  assert.strictEqual(err.status, 400);
  assert.strictEqual(err.code, "bad_request");
  assert.strictEqual(w.email.sent.length, 0);
});

Deno.test("friends identity: a code works at 9:59 and fails at 10:01", async () => {
  const w = new World();
  await sendEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu" });
  assert.strictEqual(w.email.sent[0].code, CODE);
  w.advance(9 * 60_000 + 59_000);
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: CODE }), { verified: true });
  assert.ok(w.store.profiles.has("user-a"));

  const late = new World();
  await sendEmailCode(late.verify(), "user-a", { email: "maya1@upenn.edu" });
  late.advance(10 * 60_000 + 1_000);
  const err = await failure(checkEmailCode(late.verify(), "user-a", { email: "maya1@upenn.edu", code: CODE }));
  assert.strictEqual(err.status, 400);
  assert.strictEqual(err.code, "invalid_code");
  assert.strictEqual(late.store.profiles.size, 0);
});

Deno.test("friends identity: five wrong attempts, then even the right code fails", async () => {
  const w = new World();
  await sendEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu" });
  for (let i = 0; i < 5; i++) {
    const err = await failure(checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: "000000" }));
    assert.strictEqual(err.code, "invalid_code");
  }
  assert.strictEqual(await w.store.getCode("user-a"), null);
  const right = await failure(checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: CODE }));
  assert.strictEqual(right.code, "invalid_code");
  assert.strictEqual(w.store.profiles.size, 0);
});

Deno.test("friends identity: four wrong attempts, then the right code still works; the fifth wrong one ends it", async () => {
  const w = new World();
  await sendEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu" });
  for (let i = 0; i < 4; i++) {
    assert.strictEqual((await failure(checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: "000000" }))).code, "invalid_code");
  }
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: CODE }), { verified: true });
  assert.ok(w.store.profiles.has("user-a"));
});

Deno.test("friends identity: tries counted by racing requests close the door even on the right code", async () => {
  const w = new World();
  await sendEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu" });
  // Five parallel guesses have each taken a number from the atomic counter
  // before any of them compared anything; the sixth caller is out.
  for (let i = 0; i < 5; i++) await w.store.bumpCodeAttempts("user-a");
  const err = await failure(checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: CODE }));
  assert.strictEqual(err.code, "invalid_code");
  assert.strictEqual(await w.store.getCode("user-a"), null);
  assert.strictEqual(w.store.profiles.size, 0);
});

Deno.test("friends identity: ten checks an hour per address across accounts, answered as any other failure", async () => {
  const w = new World();
  await sendEmailCode(w.verify(), "user-c", { email: "maya1@upenn.edu" });
  // Two other accounts spend the address's ten checks.
  for (let i = 0; i < 6; i++) await failure(checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: "000000" }));
  for (let i = 0; i < 4; i++) await failure(checkEmailCode(w.verify(), "user-b", { email: "maya1@upenn.edu", code: "000000" }));
  const err = await failure(checkEmailCode(w.verify(), "user-c", { email: "maya1@upenn.edu", code: CODE }));
  assert.strictEqual(err.status, 400);
  assert.strictEqual(err.code, "invalid_code");
  assert.strictEqual(w.store.profiles.size, 0);
  // The seas spelling is the same mailbox, so it is the same budget.
  const seas = await failure(checkEmailCode(w.verify(), "user-c", { email: "maya1@seas.upenn.edu", code: CODE }));
  assert.strictEqual(seas.code, "invalid_code");
  // An hour on, the window has rolled and a fresh code works.
  w.advance(61 * 60_000);
  await sendEmailCode(w.verify(), "user-c", { email: "maya1@upenn.edu" });
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-c", { email: "maya1@upenn.edu", code: CODE }), { verified: true });
});

Deno.test("friends identity: a resend replaces the code", async () => {
  const w = new World();
  await sendEmailCode(w.verify("111111"), "user-a", { email: "maya1@upenn.edu" });
  await sendEmailCode(w.verify("222222"), "user-a", { email: "maya1@upenn.edu" });
  const old = await failure(checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: "111111" }));
  assert.strictEqual(old.code, "invalid_code");
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu", code: "222222" }), { verified: true });
});

Deno.test("friends identity: every failure is the identical status and body", async () => {
  const failures: string[] = [];

  const none = new World();
  failures.push(shape(await failure(checkEmailCode(none.verify(), "user-a", { email: "maya1@upenn.edu", code: CODE }))));

  const wrong = new World();
  await sendEmailCode(wrong.verify(), "user-a", { email: "maya1@upenn.edu" });
  failures.push(shape(await failure(checkEmailCode(wrong.verify(), "user-a", { email: "maya1@upenn.edu", code: "999999" }))));

  const expired = new World();
  await sendEmailCode(expired.verify(), "user-a", { email: "maya1@upenn.edu" });
  expired.advance(11 * 60_000);
  failures.push(shape(await failure(checkEmailCode(expired.verify(), "user-a", { email: "maya1@upenn.edu", code: CODE }))));

  const otherEmail = new World();
  await sendEmailCode(otherEmail.verify(), "user-a", { email: "maya1@upenn.edu" });
  failures.push(shape(await failure(checkEmailCode(otherEmail.verify(), "user-a", { email: "noor1@upenn.edu", code: CODE }))));

  const malformed = new World();
  await sendEmailCode(malformed.verify(), "user-a", { email: "maya1@upenn.edu" });
  failures.push(shape(await failure(checkEmailCode(malformed.verify(), "user-a", { email: "maya1@upenn.edu", code: "12" }))));

  assert.strictEqual(failures.length, 5);
  for (const f of failures) assert.strictEqual(f, failures[0]);
  assert.strictEqual(JSON.parse(failures[0]).status, 400);
});

Deno.test("friends identity: send answers the same 200 for a new address and one another account owns", async () => {
  const w = new World();
  await onboard(w, "maya1", "Maya", "Rao");
  const owned = await sendEmailCode(w.verify(), "user-new", { email: "maya1@upenn.edu" });
  const fresh = await sendEmailCode(w.verify(), "user-new", { email: "brandnew1@upenn.edu" });
  assert.strictEqual(JSON.stringify(owned), JSON.stringify(fresh));
  assert.strictEqual(JSON.stringify(owned), '{"sent":true}');
});

Deno.test("friends identity: the per-address limit is silent, the per-account limit is a 429", async () => {
  const w = new World();
  // Four different accounts mail the same address: the fourth gets the same
  // answer and nothing is sent, so the limit itself reveals nothing.
  for (const who of ["user-a", "user-b", "user-c"]) {
    assert.deepStrictEqual(await sendEmailCode(w.verify(), who, { email: "maya1@upenn.edu" }), { sent: true });
  }
  assert.strictEqual(w.email.sent.length, 3);
  assert.deepStrictEqual(await sendEmailCode(w.verify(), "user-d", { email: "maya1@upenn.edu" }), { sent: true });
  assert.strictEqual(w.email.sent.length, 3);

  // One account, five different addresses is fine; the sixth is its own 429.
  const solo = new World();
  for (let i = 1; i <= 5; i++) await sendEmailCode(solo.verify(), "user-a", { email: `person${i}@upenn.edu` });
  assert.strictEqual(solo.email.sent.length, 5);
  const err = await failure(sendEmailCode(solo.verify(), "user-a", { email: "person6@upenn.edu" }));
  assert.strictEqual(err.status, 429);
  assert.strictEqual(err.code, "rate_limited");
  assert.strictEqual(solo.email.sent.length, 5);
  // An hour later the window has rolled.
  solo.advance(61 * 60_000);
  assert.deepStrictEqual(await sendEmailCode(solo.verify(), "user-a", { email: "person6@upenn.edu" }), { sent: true });
});

Deno.test("friends identity: a provider failure is a 502 and leaves no code", async () => {
  const w = new World();
  w.email.ok = false;
  const err = await failure(sendEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu" }));
  assert.strictEqual(err.status, 502);
  assert.strictEqual(err.code, "email_failed");
  assert.strictEqual(await w.store.getCode("user-a"), null);
});

Deno.test("friends identity: verifying an address another account holds moves it", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await befriend(w, maya, noor);
  assert.strictEqual(w.store.matches.size, 2);

  // A reinstall: a brand new anonymous account proves the same address.
  await sendEmailCode(w.verify(), "user-reinstall", { email: "maya1@upenn.edu" });
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-reinstall", { email: "maya1@upenn.edu", code: CODE }), { verified: true });
  assert.strictEqual(w.store.profiles.has(maya.id), false);
  const fresh = w.store.profiles.get("user-reinstall")!;
  assert.strictEqual(fresh.email, "maya1@upenn.edu");
  assert.strictEqual(fresh.firstName, null);
  assert.strictEqual(fresh.phoneHmac, null);
  assert.strictEqual(fresh.visible, false);
  // Everything that named the old account went with it.
  assert.strictEqual(w.store.matches.size, 0);
  assert.deepStrictEqual(await listFriends(w.friends(), noor.id), { candidates: [], friends: [], boops: [] });
});

Deno.test("friends identity: a second address replaces the account's own profile", async () => {
  const w = new World();
  await verified(w, "first1");
  await sendEmailCode(w.verify(), "user-first1", { email: "second1@upenn.edu" });
  await checkEmailCode(w.verify(), "user-first1", { email: "second1@upenn.edu", code: CODE });
  assert.strictEqual(w.store.profiles.size, 1);
  assert.strictEqual(w.store.profiles.get("user-first1")!.email, "second1@upenn.edu");
  // The same address again is just success.
  await sendEmailCode(w.verify(), "user-first1", { email: "second1@upenn.edu" });
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-first1", { email: "second1@upenn.edu", code: CODE }), { verified: true });
});

Deno.test("friends identity: the name lock, and a change deletes matches", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await upload(w, maya, [noor]);
  await upload(w, noor, [maya]);
  assert.strictEqual(w.store.matches.size, 2);

  w.advance(29 * DAY);
  const locked = await failure(setProfile(w.friends(), maya.id, { firstName: "Mia", lastName: "Rao" }));
  assert.strictEqual(locked.status, 409);
  assert.strictEqual(locked.code, "name_locked");
  assert.strictEqual(w.store.profiles.get(maya.id)!.firstName, "Maya");
  assert.strictEqual(w.store.matches.size, 2);

  // The same name again is a no-op: the lock clock does not restart.
  assert.deepStrictEqual(await setProfile(w.friends(), maya.id, { firstName: "Maya", lastName: "Rao" }), { ok: true });
  assert.strictEqual(w.store.profiles.get(maya.id)!.nameSetAt!.getTime(), START.getTime());
  assert.strictEqual(w.store.matches.size, 2);

  const status = await statusOf(w.friends(), maya.id);
  assert.strictEqual(status.nameLockedUntil, new Date(START.getTime() + 30 * DAY).toISOString());

  w.advance(2 * DAY);
  assert.deepStrictEqual(await setProfile(w.friends(), maya.id, { firstName: "Mia", lastName: "Rao" }), { ok: true });
  assert.strictEqual(w.store.profiles.get(maya.id)!.firstName, "Mia");
  assert.strictEqual(w.store.profiles.get(maya.id)!.nameSetAt!.getTime(), w.at.getTime());
  assert.strictEqual(w.store.matches.size, 0);
  assert.strictEqual((await statusOf(w.friends(), maya.id)).nameLockedUntil, new Date(w.at.getTime() + 30 * DAY).toISOString());
});

Deno.test("friends identity: names are validated and nothing is half written", async () => {
  const w = new World();
  const maya = await verified(w, "maya1");
  for (const [first, last] of [["", "Rao"], ["Maya", "  "], ["M4ya", "Rao"], ["Maya", "Rao<script>"], ["x".repeat(41), "Rao"], ["...", "Rao"]]) {
    const err = await failure(setProfile(w.friends(), maya.id, { firstName: first, lastName: last, phoneHash: await phoneHashOf("maya1") }));
    assert.strictEqual(err.status, 400);
  }
  // A bad name wrote nothing, not even the valid phone.
  assert.strictEqual(w.store.profiles.get(maya.id)!.phoneHmac, null);
  assert.deepStrictEqual(await setProfile(w.friends(), maya.id, { firstName: "Zoë", lastName: "O'Neil-Smith Jr." }), { ok: true });
  const none = await failure(setProfile(w.friends(), "user-nobody", { firstName: "A", lastName: "B" }));
  assert.strictEqual(none.status, 409);
  assert.strictEqual(none.code, "not_verified");
  const year = await failure(setProfile(w.friends(), maya.id, { classYear: 1999 }));
  assert.strictEqual(year.status, 400);
  await setProfile(w.friends(), maya.id, { classYear: 2028 });
  assert.strictEqual(w.store.profiles.get(maya.id)!.classYear, 2028);
});

Deno.test("friends identity: a number held and a number contested answer identically, and the contested profile never matches", async () => {
  const w = new World();
  const holder = await onboard(w, "maya1", "Maya", "Rao");
  const contender = await verified(w, "noor1");
  await setProfile(w.friends(), contender.id, { firstName: "Noor", lastName: "Khan" });
  const other = await verified(w, "dana1");
  await setProfile(w.friends(), other.id, { firstName: "Dana", lastName: "Lee" });

  const held = await setProfile(w.friends(), other.id, { phoneHash: await phoneHashOf("dana-own") });
  const contested = await setProfile(w.friends(), contender.id, { phoneHash: holder.hash });
  assert.strictEqual(JSON.stringify(held), JSON.stringify(contested));
  assert.strictEqual(JSON.stringify(held), '{"ok":true}');

  const stored = w.store.profiles.get(contender.id)!;
  assert.strictEqual(stored.phoneHmac, null);
  assert.notStrictEqual(stored.phoneClaimHmac, null);
  // A contested number still counts as "has a phone" and may turn visible on.
  assert.strictEqual((await statusOf(w.friends(), contender.id)).hasPhone, true);
  assert.deepStrictEqual(await setSettings(w.friends(), contender.id, { visible: true }), { visible: true, hiddenCourses: [] });

  // It never matches: the holder uploading the shared number finds only themselves.
  await upload(w, holder, [holder]);
  assert.strictEqual(w.store.matches.size, 0);
  // And the contested profile is not active, so its own upload is empty.
  assert.deepStrictEqual(await upload(w, contender, [holder]), { candidates: [], friends: [], boops: [] });
  assert.strictEqual(w.store.matches.size, 0);

  // When the holder leaves, a fresh claim holds.
  await leaveFriends(w.store, holder.id);
  await setProfile(w.friends(), contender.id, { phoneHash: holder.hash });
  const after = w.store.profiles.get(contender.id)!;
  assert.notStrictEqual(after.phoneHmac, null);
  assert.strictEqual(after.phoneClaimHmac, null);
});

Deno.test("friends identity: one mailbox is one profile, whatever the allowed host", async () => {
  assert.strictEqual(canonicalEmail("x@seas.upenn.edu"), "x@upenn.edu");
  assert.strictEqual(canonicalEmail("x@upenn.edu"), "x@upenn.edu");
  const sign = await makeHmac(PEPPER);
  assert.strictEqual(await emailKeyOf(sign, "x@wharton.upenn.edu"), await emailKeyOf(sign, "x@upenn.edu"));
  assert.notStrictEqual(await emailKeyOf(sign, "y@upenn.edu"), await emailKeyOf(sign, "x@upenn.edu"));

  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  await sendEmailCode(w.verify(), "user-new", { email: "maya1@seas.upenn.edu" });
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-new", { email: "maya1@seas.upenn.edu", code: CODE }), { verified: true });
  // The same takeover as for the identical address: the old profile is gone.
  assert.strictEqual(w.store.profiles.has(maya.id), false);
  assert.strictEqual(w.store.profiles.size, 1);
  assert.strictEqual(w.store.profiles.get("user-new")!.email, "maya1@seas.upenn.edu");

  // The owner proving another spelling of their own mailbox changes nothing.
  await sendEmailCode(w.verify(), "user-new", { email: "maya1@upenn.edu" });
  assert.deepStrictEqual(await checkEmailCode(w.verify(), "user-new", { email: "maya1@upenn.edu", code: CODE }), { verified: true });
  assert.strictEqual(w.store.profiles.size, 1);
  assert.strictEqual(w.store.profiles.get("user-new")!.email, "maya1@seas.upenn.edu");
});

Deno.test("friends identity: the per-address send limit counts the mailbox, not the spelling", async () => {
  const w = new World();
  await sendEmailCode(w.verify(), "user-a", { email: "maya1@upenn.edu" });
  await sendEmailCode(w.verify(), "user-b", { email: "maya1@seas.upenn.edu" });
  await sendEmailCode(w.verify(), "user-c", { email: "maya1@sas.upenn.edu" });
  assert.strictEqual(w.email.sent.length, 3);
  await sendEmailCode(w.verify(), "user-d", { email: "maya1@wharton.upenn.edu" });
  assert.strictEqual(w.email.sent.length, 3);
});

Deno.test("friends identity: a contested claim keeps the caller's own number and their results", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  await befriend(w, maya, noor);
  const before = JSON.stringify(await listFriends(w.friends(), maya.id));
  const heldBefore = w.store.profiles.get(maya.id)!.phoneHmac;
  assert.notStrictEqual(heldBefore, null);

  // Maya asks for a number someone else holds: the answer is the usual
  // {"ok":true} and nothing she can see changes, so the claim is no oracle.
  const answer = await setProfile(w.friends(), maya.id, { phoneHash: dana.hash });
  assert.strictEqual(JSON.stringify(answer), '{"ok":true}');
  const stored = w.store.profiles.get(maya.id)!;
  assert.strictEqual(stored.phoneHmac, heldBefore);
  const parked = stored.phoneClaimHmac;
  assert.notStrictEqual(parked, null);
  assert.strictEqual(JSON.stringify(await listFriends(w.friends(), maya.id)), before);
  assert.strictEqual(w.store.matches.size, 2);

  // The parked claim is retried by `match` although she holds another number:
  // once the holder leaves it takes effect.
  const danaHmac = w.store.profiles.get(dana.id)!.phoneHmac;
  await leaveFriends(w.store, dana.id);
  await upload(w, maya, []);
  const after = w.store.profiles.get(maya.id)!;
  assert.strictEqual(after.phoneHmac, parked);
  assert.strictEqual(after.phoneHmac, danaHmac);
  assert.strictEqual(after.phoneClaimHmac, null);
});

// The opposite rule was written first and removed in review: wiping matches
// only when a move SUCCEEDS told a caller, by their own emptied list, that the
// number they tried was free, and by an unchanged list that it was taken.
Deno.test("friends identity: moving to a different number changes nothing the caller can see", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await befriend(w, maya, noor);
  const before = JSON.stringify(await listFriends(w.friends(), maya.id));

  await setProfile(w.friends(), maya.id, { phoneHash: await phoneHashOf("maya-new") });
  assert.strictEqual(w.store.matches.size, 2);
  assert.strictEqual(JSON.stringify(await listFriends(w.friends(), maya.id)), before);
});
