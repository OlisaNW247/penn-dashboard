// The boop push (docs/FRIENDS_BACKEND.md): an ordinary alert push to the
// receiver's phone, "<first name> booped you <emoji>". It builds on the
// Sweeper's APNs plumbing (`apns.ts`: the provider token cache, the host,
// the answer reader), so the one ES256 key and its twenty-minute token rule
// are shared and there is a single place that knows Apple's rules.
//
// Unlike the Sweeper push this one is NOT content-free: the text names the
// sender, because that is the whole point of the notification. It is sent
// only when `LHF_FRIENDS_PUSH_ENABLED=1` and only to tokens the receiver
// registered. A failed send is reported as a count and never fails the boop.
import {
  apnsCredentialsFromEnv,
  type ApnsCredentials,
  type ApnsResult,
  forgetProviderToken,
  hostFor,
  providerToken,
  readAPNsAnswer,
} from "./apns.ts";
import type { BoopPusher, PushKind } from "./friends.ts";
import type { PushTokenRow } from "./friendsStore.ts";

/** An old boop is not worth showing: an hour. */
export const BOOP_EXPIRATION_SECONDS = 3600;

export function boopPushBody(text: string, kind: PushKind = "boop"): string {
  return JSON.stringify({
    aps: { alert: { title: "smooth", body: text }, sound: "default", "thread-id": kind === "boop" ? "boops" : "friends" },
    lhf: kind,
  });
}

async function sendAlert(
  row: PushTokenRow,
  text: string,
  now: number,
  credentials: ApnsCredentials,
  fetchFn: typeof fetch,
  kind: PushKind,
): Promise<ApnsResult> {
  const jwt = await providerToken(credentials, now);
  let response: Response;
  try {
    response = await fetchFn(`${hostFor(row.environment)}/3/device/${row.token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${jwt}`,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-topic": credentials.topic,
        "apns-expiration": String(Math.floor(now / 1000) + BOOP_EXPIRATION_SECONDS),
        "content-type": "application/json",
      },
      body: boopPushBody(text, kind),
    });
  } catch (err) {
    // The class only: an error message may hold the URL, and so the token.
    return { status: 0, reason: err instanceof Error ? err.constructor.name : "transport", outcome: "failed" };
  }
  let body: unknown = null;
  try {
    const raw = await response.text();
    body = raw ? JSON.parse(raw) : null;
  } catch {
    body = null;
  }
  return readAPNsAnswer(response.status, body);
}

export class ApnsBoopPusher implements BoopPusher {
  private readonly env: (key: string) => string | undefined;
  private readonly fetchFn?: typeof fetch;

  constructor(env?: (key: string) => string | undefined, fetchFn?: typeof fetch) {
    this.env = env ?? ((k: string) => Deno.env.get(k));
    this.fetchFn = fetchFn;
  }

  /** Sends to each token in turn and returns the ones Apple says are gone
   *  (410 unregistered, or a 400 BadDeviceToken: the token is wrong for this
   *  environment and will never work), so the caller deletes them. */
  async send(tokens: PushTokenRow[], body: string, now: number, kind: PushKind = "boop"): Promise<{ gone: string[] }> {
    const gone: string[] = [];
    const send = this.fetchFn ?? fetch;
    for (const row of tokens) {
      const credentials = apnsCredentialsFromEnv(row.environment, this.env);
      let result = await sendAlert(row, body, now, credentials, send, kind);
      if (result.outcome === "remint") {
        // One retry with a fresh provider token, as the Sweeper does.
        forgetProviderToken(credentials.keyID);
        result = await sendAlert(row, body, now, credentials, send, kind);
      }
      if (result.outcome === "unregistered" || result.outcome === "badToken") gone.push(row.token);
    }
    return { gone };
  }
}
