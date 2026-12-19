// Shared scaffolding for the friends tests (`friendsIdentity`, `friendsMatching`,
// `friendsBoops`, `friendsDeletion`). Not a test file itself (no `.test.` in
// the name), so `deno test test/` imports it without running it.
//
// A `World` owns one memory store, one memory mailbox, one recording pusher
// and a clock the test moves by hand. Every action is called through the same
// exported functions the edge handlers call, with a fresh context each time,
// so the rules under test are the production rules and the clock is fixed.
import { MemoryFriendsStore } from "../../supabase/functions/_shared/friendsStoreMemory.ts";
import { MemoryEmailSender } from "../../supabase/functions/_shared/email.ts";
import type { PushTokenRow } from "../../supabase/functions/_shared/friendsStore.ts";
import {
  type BoopPusher,
  checkEmailCode,
  decideMatch,
  type FriendsContext,
  matchContacts,
  type PushKind,
  sendEmailCode,
  setProfile,
  setSettings,
  type VerifyContext,
} from "../../supabase/functions/_shared/friends.ts";
import { HttpError } from "../../supabase/functions/_shared/http.ts";

export const PEPPER = "test-pepper-0123456789abcdefghijklmnopqrstuv";
export const START = new Date("2026-12-19T15:00:00.000Z");
export const DAY = 86_400_000;
export const CODE = "123456";

export class RecordingPusher implements BoopPusher {
  calls: Array<{ tokens: PushTokenRow[]; body: string; kind: PushKind }> = [];
  /** Set to model APNs being down. */
  fail = false;
  /** Tokens the next answer calls gone. */
  goneTokens: string[] = [];

  send(tokens: PushTokenRow[], body: string, _now: number, kind: PushKind = "boop"): Promise<{ gone: string[] }> {
    if (this.fail) return Promise.reject(new Error("apns is down"));
    this.calls.push({ tokens, body, kind });
    return Promise.resolve({ gone: [...this.goneTokens] });
  }
}

export class World {
  at: Date = new Date(START.getTime());
  readonly email = new MemoryEmailSender();
  readonly push = new RecordingPusher();
  pushEnabled = false;
  readonly store: MemoryFriendsStore;

  constructor() {
    this.store = new MemoryFriendsStore(() => this.at.getTime());
  }

  advance(ms: number): void {
    this.at = new Date(this.at.getTime() + ms);
  }

  verify(code: string = CODE): VerifyContext {
    return { store: this.store, pepper: PEPPER, now: this.at, email: this.email, randomCode: () => code };
  }

  friends(): FriendsContext {
    return { store: this.store, pepper: PEPPER, now: this.at, push: this.push, pushEnabled: this.pushEnabled };
  }
}

export interface U {
  id: string;
  label: string;
  email: string;
  /** The client's phone hash (SHA-256 of an invented number), as the phone would upload it. */
  hash: string;
}

export async function sha256Hex(text: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return Array.from(digest, (b) => b.toString(16).padStart(2, "0")).join("");
}

/** An invented phone number's hash. Never a real number. */
export function phoneHashOf(label: string): Promise<string> {
  return sha256Hex(`+1999000${label}`);
}

/** Verifies an address through the real send and check actions; no name, no number. */
export async function verified(world: World, label: string): Promise<U> {
  const u: U = { id: `user-${label}`, label, email: `${label}@upenn.edu`, hash: await phoneHashOf(label) };
  await sendEmailCode(world.verify(), u.id, { email: u.email });
  await checkEmailCode(world.verify(), u.id, { email: u.email, code: CODE });
  return u;
}

/** Sets only the named half of a verified user's profile (name, phone or both). */
export async function setupProfile(world: World, u: U, parts: { name: boolean; phone: boolean }): Promise<void> {
  const input: Record<string, unknown> = {};
  if (parts.name) Object.assign(input, { firstName: "Maya", lastName: "Rao" });
  if (parts.phone) input.phoneHash = u.hash;
  await setProfile(world.friends(), u.id, input);
}

/** A fully set-up user: verified, named, number claimed, visible unless told otherwise. */
export async function onboard(
  world: World,
  label: string,
  first: string,
  last: string,
  opts: { visible?: boolean; hash?: string } = {},
): Promise<U> {
  const u = await verified(world, label);
  if (opts.hash) u.hash = opts.hash;
  await setProfile(world.friends(), u.id, { firstName: first, lastName: last, phoneHash: u.hash });
  if (opts.visible !== false) await setSettings(world.friends(), u.id, { visible: true });
  return u;
}

export function upload(world: World, who: U, others: U[]) {
  return matchContacts(world.friends(), who.id, { hashes: others.map((o) => o.hash) });
}

export function confirm(world: World, who: U, other: U) {
  return decideMatch(world.friends(), who.id, { userId: other.id }, "confirmed");
}

/** Both upload, both confirm: the two are friends. */
export async function befriend(world: World, a: U, b: U): Promise<void> {
  await upload(world, a, [b]);
  await upload(world, b, [a]);
  await confirm(world, a, b);
  await confirm(world, b, a);
}

/** The HttpError a promise rejects with; fails the test when it resolves. */
export async function failure(promise: Promise<unknown>): Promise<HttpError> {
  try {
    await promise;
  } catch (err) {
    if (err instanceof HttpError) return err;
    throw err;
  }
  throw new Error("expected an HttpError, but the call succeeded");
}

export function keys(value: unknown): string[] {
  return Object.keys(value as Record<string, unknown>).sort();
}
