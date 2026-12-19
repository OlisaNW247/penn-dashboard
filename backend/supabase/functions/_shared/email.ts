// Sends the six-digit Penn email code (docs/FRIENDS_BACKEND.md). One method on
// purpose: the function layer never needs to know which provider is behind it,
// and the tests plug in `MemoryEmailSender` and read the code straight off it.
//
// Nothing here logs an address or a code. The one line this file may print
// names a missing secret (an operator mistake), never a value. The wrong
// version logs "sent code 123456 to maya@upenn.edu" for debugging and leaves
// a verification code and a student's address in the function log forever.

export interface EmailSender {
  /** True when the provider accepted the message. */
  sendCode(to: string, code: string): Promise<boolean>;
}

export const CODE_EMAIL_SUBJECT = "your smooth code";

export function codeEmailText(code: string): string {
  return `your smooth code is ${code}. it works for 10 minutes. if you didn't ask for it, ignore this email.`;
}

/** Resend (https://resend.com): `POST /emails` with a bearer key. */
export class ResendEmailSender implements EmailSender {
  private readonly env: (key: string) => string | undefined;
  private readonly fetchFn?: typeof fetch;

  constructor(env?: (key: string) => string | undefined, fetchFn?: typeof fetch) {
    this.env = env ?? ((k: string) => Deno.env.get(k));
    this.fetchFn = fetchFn;
  }

  async sendCode(to: string, code: string): Promise<boolean> {
    const apiKey = this.env("RESEND_API_KEY");
    const from = this.env("LHF_FRIENDS_EMAIL_FROM");
    if (!apiKey || !from) {
      console.error(`friends: email secret ${!apiKey ? "RESEND_API_KEY" : "LHF_FRIENDS_EMAIL_FROM"} is not set`);
      return false;
    }
    try {
      // Looked up at call time so a test's replaced `fetch` is the one used.
      const send = this.fetchFn ?? fetch;
      const response = await send("https://api.resend.com/emails", {
        method: "POST",
        headers: { authorization: `Bearer ${apiKey}`, "content-type": "application/json" },
        body: JSON.stringify({ from, to: [to], subject: CODE_EMAIL_SUBJECT, text: codeEmailText(code) }),
      });
      return response.ok;
    } catch {
      return false;
    }
  }
}

/** For tests: records every message instead of sending it. */
export class MemoryEmailSender implements EmailSender {
  readonly sent: Array<{ to: string; code: string }> = [];
  /** Set to false to model a provider failure. */
  ok = true;

  sendCode(to: string, code: string): Promise<boolean> {
    if (!this.ok) return Promise.resolve(false);
    this.sent.push({ to, code });
    return Promise.resolve(true);
  }
}
