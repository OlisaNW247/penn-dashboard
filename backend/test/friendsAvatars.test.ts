// Profile pictures (docs/FRIENDS_BACKEND.md, "Profile pictures"): the set,
// fetch and delete actions, who may fetch, that every refusal is the same
// `{ jpeg: null }`, the `avatar` version on a friend, the limits and the
// cascade on leaving. The memory store mimics the table's foreign key, size
// check and cascade; the SQL test pins the real ones.
import { strict as assert } from "node:assert";
import {
  blockUser,
  fetchAvatar,
  friendsInCourse,
  leaveFriends,
  listFriends,
  putAvatar,
  removeAvatar,
  setSettings,
  statusOf,
} from "../supabase/functions/_shared/friends.ts";
import { befriend, DAY, failure, keys, onboard, upload, type U, World } from "./support/friendsHarness.ts";

/** A made-up JPEG: the three signature bytes then filler, as base64. */
function jpegBytes(length = 40, fill = 7): Uint8Array {
  const bytes = new Uint8Array(length).fill(fill);
  bytes[0] = 0xff;
  bytes[1] = 0xd8;
  bytes[2] = 0xff;
  return bytes;
}

function b64(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(binary);
}

const NONE = { jpeg: null };

async function pair(): Promise<{ w: World; maya: U; noor: U }> {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await befriend(w, maya, noor);
  return { w, maya, noor };
}

Deno.test("friends avatars: set, then the owner gets the same bytes and the version back", async () => {
  const { w, maya } = await pair();
  const bytes = jpegBytes(300, 9);
  const set = await putAvatar(w.friends(), maya.id, { jpeg: b64(bytes) });
  const version = Math.floor(w.at.getTime() / 1000);
  assert.deepStrictEqual(set, { ok: true, avatar: version });
  assert.deepStrictEqual(keys(set), ["avatar", "ok"]);

  const got = await fetchAvatar(w.friends(), maya.id, { id: maya.id });
  assert.deepStrictEqual(keys(got), ["avatar", "jpeg"]);
  assert.deepStrictEqual(got, { jpeg: b64(bytes), avatar: version });
});

Deno.test("friends avatars: a confirmed friend fetches it and sees the version in the list", async () => {
  const { w, maya, noor } = await pair();
  const before = await listFriends(w.friends(), noor.id);
  // No picture, no key: a person without one looks exactly as before.
  assert.deepStrictEqual(keys(before.friends[0]), ["boop", "classYear", "firstName", "id", "lastName", "shared"]);
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);

  const { avatar } = await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes()) });
  const list = await listFriends(w.friends(), noor.id);
  assert.strictEqual(list.friends[0].avatar, avatar);
  assert.deepStrictEqual(keys(list.friends[0]), ["avatar", "boop", "classYear", "firstName", "id", "lastName", "shared"]);
  const got = await fetchAvatar(w.friends(), noor.id, { id: maya.id });
  assert.deepStrictEqual(got, { jpeg: b64(jpegBytes()), avatar });
  // Maya sees no avatar on Noor, who has none.
  assert.strictEqual((await listFriends(w.friends(), maya.id)).friends[0].avatar, undefined);
});

Deno.test("friends avatars: the course list carries the version too", async () => {
  const { w, maya, noor } = await pair();
  w.store.setEnrollment(maya.id, "c1", "CIS 2400", "Programming", "fall 2026", w.at);
  w.store.setEnrollment(noor.id, "c1", "CIS 2400", "Programming", "fall 2026", w.at);
  assert.deepStrictEqual(keys((await friendsInCourse(w.friends(), noor.id, { courseId: "c1" })).friends[0]), ["firstName", "id", "lastName"]);
  const { avatar } = await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes()) });
  const course = await friendsInCourse(w.friends(), noor.id, { courseId: "c1" });
  assert.strictEqual(course.friends[0].avatar, avatar);
});

Deno.test("friends avatars: everyone who may not see it, and an unknown id, get exactly { jpeg: null }", async () => {
  const { w, maya, noor } = await pair();
  await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes()) });
  const dana = await onboard(w, "dana1", "Dana", "Lee");
  const eli = await onboard(w, "eli1", "Eli", "Park");

  // A stranger with no match row.
  assert.deepStrictEqual(await fetchAvatar(w.friends(), dana.id, { id: maya.id }), NONE);
  // A candidate: both uploaded, nobody confirmed.
  await upload(w, maya, [eli]);
  await upload(w, eli, [maya]);
  assert.strictEqual((await listFriends(w.friends(), eli.id)).candidates.length, 1);
  assert.deepStrictEqual(await fetchAvatar(w.friends(), eli.id, { id: maya.id }), NONE);
  // The candidate list never carries a version.
  assert.deepStrictEqual(keys((await listFriends(w.friends(), eli.id)).candidates[0]), ["firstName", "id", "lastName"]);
  // An id that does not exist, and a non-string id.
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: "no-such-user" }), NONE);
  assert.strictEqual((await failure(fetchAvatar(w.friends(), noor.id, { id: 5 }))).status, 400);
  // A caller with no profile at all.
  assert.deepStrictEqual(await fetchAvatar(w.friends(), "nobody", { id: maya.id }), NONE);

  // Still served while friends...
  assert.notDeepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);
  // ...a visibility-off owner takes it out of every answer at once...
  await setSettings(w.friends(), maya.id, { visible: false });
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);
  // ...and the owner still gets their own.
  assert.notDeepStrictEqual(await fetchAvatar(w.friends(), maya.id, { id: maya.id }), NONE);
  await setSettings(w.friends(), maya.id, { visible: true });
  assert.notDeepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);

  // A suspended owner's picture is never served, and they are not listed.
  await w.store.setSuspended(maya.id, w.at);
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);
  assert.deepStrictEqual((await listFriends(w.friends(), noor.id)).friends, []);
  await w.store.setSuspended(maya.id, null);

  // A blocked pair, in either direction.
  await blockUser(w.friends(), noor.id, { userId: maya.id });
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);
  assert.deepStrictEqual(await fetchAvatar(w.friends(), maya.id, { id: noor.id }), NONE);
});

Deno.test("friends avatars: only a JPEG of 4 to 65,536 bytes is accepted", async () => {
  const { w, maya } = await pair();
  const refuse = async (jpeg: unknown) => {
    const err = await failure(putAvatar(w.friends(), maya.id, { jpeg }));
    assert.strictEqual(err.status, 400);
    assert.strictEqual(err.code, "invalid_image");
  };
  const png = jpegBytes(40);
  png.set([0x89, 0x50, 0x4e], 0);
  await refuse(b64(png));
  await refuse(b64(new Uint8Array([0xff, 0xd8, 0xff]))); // 3 bytes
  await refuse(b64(jpegBytes(65537)));
  await refuse(b64(jpegBytes(200_000)));
  await refuse("not base64!!");
  await refuse(b64(jpegBytes()).replace(/.$/, "\n"));
  await refuse(b64(jpegBytes()).replaceAll("/", "_"));
  await refuse("");
  await refuse(5);
  await refuse(null);
  await refuse(undefined);
  assert.strictEqual(w.store.avatars.size, 0);

  // The edges are inside.
  assert.deepStrictEqual((await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes(4)) })).ok, true);
  assert.deepStrictEqual((await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes(65536)) })).ok, true);
  assert.strictEqual(w.store.avatars.get(maya.id)!.jpeg.length, 65536);
});

Deno.test("friends avatars: a profile is required to set one", async () => {
  const w = new World();
  const err = await failure(putAvatar(w.friends(), "no-profile", { jpeg: b64(jpegBytes()) }));
  assert.strictEqual(err.status, 409);
  assert.strictEqual(err.code, "not_verified");
});

Deno.test("friends avatars: a new picture replaces the old and moves the version; delete removes it", async () => {
  const { w, maya, noor } = await pair();
  const first = (await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes(40, 1)) })).avatar;
  w.advance(5000);
  const second = (await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes(40, 2)) })).avatar;
  assert.strictEqual(second, first + 5);
  assert.strictEqual(w.store.avatars.size, 1);
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), { jpeg: b64(jpegBytes(40, 2)), avatar: second });

  assert.deepStrictEqual(await removeAvatar(w.friends(), maya.id), { ok: true });
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);
  assert.strictEqual((await listFriends(w.friends(), noor.id)).friends[0].avatar, undefined);
  // Deleting nothing is not an error.
  assert.deepStrictEqual(await removeAvatar(w.friends(), maya.id), { ok: true });
});

Deno.test("friends avatars: leaving removes the picture, and so does deleting the account", async () => {
  const { w, maya, noor } = await pair();
  await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes()) });
  await putAvatar(w.friends(), noor.id, { jpeg: b64(jpegBytes()) });
  assert.deepStrictEqual(await leaveFriends(w.store, maya.id), { left: true });
  assert.strictEqual(w.store.avatars.has(maya.id), false);
  assert.strictEqual(w.store.avatars.has(noor.id), true);
  assert.deepStrictEqual(await fetchAvatar(w.friends(), noor.id, { id: maya.id }), NONE);

  w.store.removeUser(noor.id);
  assert.strictEqual(w.store.avatars.size, 0);
});

Deno.test("friends avatars: ten changes a day, then 429, and the window rolls", async () => {
  const { w, maya } = await pair();
  for (let i = 0; i < 10; i++) await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes(40, i)) });
  const err = await failure(putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes()) }));
  assert.strictEqual(err.status, 429);
  assert.strictEqual(err.code, "rate_limited");
  // The refused picture was not stored.
  assert.strictEqual(w.store.avatars.get(maya.id)!.jpeg[3], 9);
  // A refused (invalid) image does not spend the allowance.
  w.advance(DAY + 1000);
  await failure(putAvatar(w.friends(), maya.id, { jpeg: "nope" }));
  assert.strictEqual((await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes()) })).ok, true);
});

Deno.test("friends avatars: status carries the caller's own version only when there is one", async () => {
  const { w, maya, noor } = await pair();
  const ctx = { store: w.store, now: w.at };
  assert.strictEqual("avatar" in (await statusOf(ctx, maya.id)), false);
  const { avatar } = await putAvatar(w.friends(), maya.id, { jpeg: b64(jpegBytes()) });
  assert.strictEqual((await statusOf(ctx, maya.id)).avatar, avatar);
  // Someone else's picture is never in your status.
  assert.strictEqual("avatar" in (await statusOf(ctx, noor.id)), false);
  // No profile: the unverified shape is unchanged.
  assert.strictEqual("avatar" in (await statusOf(ctx, "nobody")), false);
});
