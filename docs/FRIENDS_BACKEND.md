# Friends in your classes: the backend

2026-12-19, branch `claude/friends-2026-12-19` (off `olisa/degree-tab`).
**Built and tested on a runner. Not deployed. No migration applied, no secret
set, no provider account made.** The phone side does not exist yet: the three
front-end directions are in `docs/friends-ui/index.html`, and Olisa and Marco
pick one before any Swift is written.

The contract for every request and response is `backend/PROTOCOL.md` →
"Friends". This file is the design, the threat model and the deploy
checklist.

## What it is

If someone is in your phone's contacts and uses Smooth, you see that they
are in a class with you now, or took a class you are taking or planning.
Nothing is added by hand. You can send a friend one emoji (a boop), and not
another until they send one back.

Olisa's decisions, which the design follows:

- Automatic through contacts. A link or QR code is a secondary path and is
  **not built here** (it needs its own design: a link is a way round the
  mutual rule).
- Free to run: no SMS. A 6-digit code emailed to an `@upenn.edu` address
  proves a Penn student. The phone number is typed in, unverified, and used
  only as a matching key.
- Two rules against impersonation: both people have each other's number,
  and the name on your contact card matches the other person's verified
  name.
- One switch, "show me to my contacts", on at the end of setup (the owner's
  call of 2026-12-19; see "The privacy decision"), the server default being
  off until the phone sends it. Each class can be hidden. Only course codes, names and terms are ever shown.
- Penn only.

## The central fact

Until now every Penn install has been an anonymous account, and the
student's own data stays on the phone. **This feature ends that for anyone
who turns it on.** The server will hold, for an opted-in student: their Penn
email address, their name, a keyed hash of their phone number, who they are
matched with, which classes they are in (already held, as anonymous
enrolment rows, now attached to a name), and which classes they took. That
is a decision about what Smooth is, and it is Olisa's and Marco's to make
before a deploy. See "The privacy decision" at the end.

Nothing changes for a student who never opens the feature: no row is
created, and their enrolment rows stay tied to an anonymous id.

## Design

Two functions, twelve tables, one migration
(`20261219090000_friends.sql`). Rules live in `_shared/friends.ts` over the
storage contract `_shared/friendsStore.ts`, which has a memory
implementation (tests) and a PostgREST one (production), the pattern of the
agent connection and the Sweeper wake.

### `penn-verify`: who you are

- `send` emails a 6-digit code. It lasts 10 minutes and allows 5 wrong
  tries. Limits: 5 sends an hour per account (answered 429), 3 an hour per
  address (enforced silently, so the answer never says whether an address
  is known).
- `check` links the verified address to the caller's existing anonymous
  account by creating a `friend_profiles` row. Every failure is the same
  answer, and guesses are capped per account (20 an hour) and per mailbox
  across accounts (10 an hour): a correct guess would take over the mailbox's
  profile, so the per-mailbox cap is the one that matters.
- One profile per mailbox, not per address: `x@seas.upenn.edu` and
  `x@upenn.edu` are the same person, so the key is the local part
  (`email_key`, a keyed hash of `x@upenn.edu`). A student whose school
  gives them a differently spelled alias could still hold two. If the address already belongs to another account (the student
  reinstalled, which makes a new anonymous account), the address moves: the
  email proves identity, the old profile is deleted with everything hanging
  off it, and the student enters name and number again.
- `profile` sets the name, the phone hash and an optional class year.
- `status`, and `leave`, which deletes everything this feature holds.

Email goes through an `EmailSender` interface. Production is Resend's HTTP
API; tests use a fake. Resend's free plan is 3,000 emails a month and
**100 a day**, and needs a sending domain verified with DNS records (both
read on Resend's own pages, 2026-12-19). 100 a day is a ceiling on sign-ups
per day; past it the function answers 502 and the student tries tomorrow.

### The verified name: what could be confirmed, and what is built

The name check is only as good as the name's source, so this was researched
(2026-12-19, web only):

| Source | Finding |
|---|---|
| Penn's public directory (`directory.apps.upenn.edu`) | Confirmed: a web form, anonymous searches capped at 20 results, "not to be used for solicitation". No API. Whether a student appears without a PennKey login, and whether they can opt out, was **not** confirmed. Not a source a server should scrape. |
| A public Penn LDAP | None found. |
| The name Canvas reports | The phone can read it with the student's session. The phone sends it, so a modified client can send any name. |
| Penn Labs Platform (OAuth backed by PennKey) | Confirmed from its source: returns `pennid`, `first_name` (the preferred name), `last_name`, `email`. Registration of a client is by Penn Labs' approval; how to ask was not found. |
| Penn WebLogin (Shibboleth) as a registered service | Penn's identity provider would sign `displayName`. Registration goes through Penn ISC and, as far as could be read, needs a Penn sponsor. |

**Built: the Canvas name, sent by the phone**, stored with
`name_source = 'canvas'`. Two things limit what a liar gains:

1. The name locks. It can be set once freely; a change is allowed once in
   30 days and deletes every match, so both sides check the new name.
2. Every profile is tied to a real, verified Penn mailbox. An impersonator
   is not anonymous: a report shows Olisa the address.

**Residual risk, plainly.** A Penn student with a modified client can
register a friend's phone number (numbers are unverified) under that
friend's name (names are client-sent). They would then appear, to people
who have the real friend's number saved under that name **and** whose own
numbers the attacker uploads, as that friend, and could see those people's
class codes. They cannot do it without a Penn mailbox of their own, and one
report exposes it. If the real friend registered first, the attacker's
claim on the number is silently parked and matches no one.

**The real fix needs Penn's cooperation**: a Penn Labs OAuth client or a
WebLogin registration would give a name signed by Penn, and would also
replace the email code. `name_source` exists so a second, stronger source
can be added without a migration. Worth asking Penn Labs first: Smooth
already signs in through their Platform for course reviews.

### The phone number

The phone normalises to E.164 and sends `SHA-256(E.164)`. The server stores
only `HMAC-SHA256(pepper, that hash)`; the pepper is the function secret
`LHF_FRIENDS_PEPPER` and never reaches the database. The SHA-256 itself is
never stored or logged.

One live profile per number (a unique index). **A conflict**: the first
profile to claim a number holds it. A later claimant gets the same answer
as a success and is stored as a parked claim (`phone_claim_hmac`); a
claimant who already held another number keeps it, so their own lists do
not change and cannot be used to tell that the new number was taken. Neither side is told. The alternatives were worse: letting the
newcomer take the number lets anyone knock a student out by typing their
number; freezing both does the same. The cost of first-holder-wins is
squatting (register a victim's number before they join), which is the
impersonation case above and is handled by report. When a holder leaves, a
parked claimant takes the number at their next `match`.

### Matching without an address book

The phone sends SHA-256 hashes of its contacts' numbers, at most 1,000 a
call and 12 calls an hour. The server HMACs each, looks only among profiles
that are verified, visible and not suspended, and **writes a row only for a
hash that is a user**: "A has U's number". Everything else in the upload is
dropped when the request ends. A contact who does not use Smooth leaves no
trace.

**A deliberate change from the brief.** The brief had the server return
every candidate at once and store nothing until confirmation. That makes
`match` an oracle: any Penn student could upload hashes of number ranges
and read back the name behind every registered number. So a candidate is
revealed to A only when U has also uploaded A's number. That is rule 1
(mutual numbers) enforced before a name is shown instead of after, and it
needs the one-sided rows. They hold users only, are deleted after 90 days
without a refresh, and go when either profile goes.

Then rule 2, on the phone: it compares its own contact card's name with
U's verified name (first name at least) and calls `confirm` or `reject`.
Contact names never leave the phone. A friendship exists when both sides
have confirmed. A modified client can skip its own name check; that only
removes its own protection.

**"is this them?"** When the names disagree the phone no longer rejects: a
rejection is permanent and silent, and in the campus simulation a saved name
like "Roomie" kept 17% of true friend pairs apart. The candidate is left
undecided on the server and the student is asked, on the Friends page, with
the verified name beside their own saved name: yes calls `confirm`, no calls
`reject`. The server needed no change: an undecided row shows the other side
nothing, however long it stands (pinned in `friendsMatching.test.ts`). The
saved name is kept in the phone's friends file and is in no request. A
waiting question does not make the phone upload its contacts again. A number
whose cards carry no name at all is still rejected, as there is nothing to
ask with. What this trades: an impersonator who used to be refused by the
phone is now refused by the student, who can tap yes by mistake.

A friend who joins later appears because the phone re-runs `match` when
the app opens (the whole list, since the server keeps nothing about
non-users to diff against; at most daily is plenty). So the earlier joiner
does not wait for that, `list` says `nudge: true` when someone active has
matched their number since their own last upload, and the phone uploads
then. It names and counts nobody, but it does tell a caller that somebody
holding their number is on Smooth. The upload clears it, even when that
number is not in their contacts.

### Classes

- **Current**: the `enrollments` rows the server already keeps, seen in the
  last 45 days, joined to `courses` for code, name and term. A Canvas site
  whose code is not a course code (a club) is never shown. One whose name
  happens to look like a course code ("TAP 2028") passes the server's filter
  and only the phone's own rule catches it (PROTOCOL.md, Limitations).
- **Past**: `friend_past_courses` (code and term), uploaded by the phone
  from Canvas's concluded courses, only while visible, deleted when the
  switch goes off.
- `course` answers "friends in this class", `took` answers "friends who
  took or are taking these codes" (degree mode's planned and current
  classes), `friend` is one friend's page, `list` is everything for the
  home screen.
- Hiding a class removes you from results for that code, current and past.
- Responses hold names, class year, course code, course name and term.
  Never a time, room, section, email, number or hash. Tests pin the exact
  key sets.

### Same professor

`took` and `friend` can tell the caller that a friend took a class with a
professor the caller has now: one optional key, `sameProfessor: true`, on
that person (or `tookYours` row). It is never `false` and never carries a
name, an id or a section, so "different professor" and "we do not know"
look the same on the wire.

How it works: the phone sends the section of each past class
(`friend_past_courses.section`, 1 to 4 digits, stored for this and nothing
else). The server converts the term to Penn's semester code (`fall 2025` to
`2025C`) and reads the lecture instructors from Penn Labs' public course API,
the same source `catalog.ts` uses, through the same fetch (timeouts, headers),
keyed by Penn Labs' instructor id or else the lowercased name. It does not
use `catalog_courses` for the current term, because that table keeps names
only and the two sides must be keyed the same way. Results are cached in
`friend_course_instructors` (public data, no user id). The caller's own
section is `courses.section`. The flag needs both instructor sets known:
a known lecture section, or a course whose lecture sections all share the
same instructors. Recitation TAs are ignored. A request makes at most 6
uncached fetches, concurrently, under one deadline of about 2.8 s; anything
slower is unknown this time and filled in for the next request. People with
the flag sort first. `LHF_FRIENDS_PROFESSORS=0` switches it off with no
deploy. Unverified: Penn Labs' answer for old semesters from a real request;
tests use fakes in Penn Labs' documented shape.

### Visibility

`visible` is off on the server until the phone sets it, which it does when
the student taps done at the end of setup (the student can turn it off there
or later), and that needs a name and a number. **Off means off both ways**: you are in nobody's results and your
own lists are empty. (The alternative, seeing friends while hidden, is
lurking. This is a product call and easy to flip: one function,
`isActive`.) Turning it off takes effect on the next request by anyone.

### Boops

One row per pair holds only the latest boop, because the rule needs whose
turn it is, not a history. Sending is one atomic statement
(`friend_send_boop`): it succeeds if there is no row or the last boop came
from the other person. 30 per sender in 24 hours. Emoji from a fixed list of 12,
so a boop cannot carry text. Friends only; a block deletes the pair's row.

Push needs APNs. `friend_push_tokens` and a sender exist behind
`LHF_FRIENDS_PUSH_ENABLED=1`, off by default, reusing the Sweeper's APNs
credentials (`LHF_APNS_*`), which nobody has created yet. Without push the
phone shows pending boops when it opens (`list` → `boops`).

### Report and block

`block` hides two people from each other everywhere and deletes their match
and boop rows; it survives re-uploads. `report` stores a reason and an
optional note, then blocks. Three different reporters within 7 days suspend
a profile automatically (out of every result, nothing deleted) until Olisa
looks.

**How Olisa sees and acts on reports** (Supabase dashboard → SQL editor;
there is no admin screen):

```sql
-- what is waiting
select * from public.friend_reports_open order by created_at desc;

-- suspend someone (hidden everywhere, evidence kept)
update public.friend_profiles set suspended_at = now() where user_id = '<reported_user_id>';

-- lift a suspension (the second line, so it does not come back if they leave and rejoin)
update public.friend_profiles set suspended_at = null where user_id = '<reported_user_id>';
delete from public.friend_tombstones where email_key = (select email_key from public.friend_profiles where user_id = '<reported_user_id>');

-- close a report
update public.friend_reports set status = 'actioned' where id = <report_id>;  -- or 'dismissed'

-- remove someone from the feature entirely (they can verify again)
delete from public.friend_profiles where user_id = '<reported_user_id>';
```

App Review 1.2 also wants a published contact address and a way to act
within 24 hours; the review notes need both before a submission.

### Deletion

`friend_profiles` is the root. Every other friends table references it with
`on delete cascade`, on both sides of every pair, so deleting one profile
removes that student's rows **and other people's rows about them**: matches
to them, blocks of them, boops with them, reports about them. Three ways in:
`leave`; `delete-account` (which a Canvas disconnect calls), where
`deleteUserData` deletes the profile right after the Sweeper's rows; and the
auth user's own cascade as the backstop.

**One thing outlives a profile, on purpose.** Found in review: if deletion
removed everything, a suspended student, or one somebody blocked, could
leave, verify the same mailbox again and come back clean. So when a profile
is deleted, a database trigger keeps two kinds of marker, each a keyed hash
of a mailbox and nothing else: "this mailbox was suspended", and "this
mailbox blocked that one". When either mailbox verifies again, a second
trigger puts the suspension or the block back. No address, name, number or
class survives, the markers cannot be read back into addresses without the
pepper, and they are deleted after two years. The proposed privacy text
says so. Lifting a suspension for good means deleting its marker too (the
SQL below).

### Profile pictures

Added 2026-12-19, in its own migration (`20261219100000_friend_avatars.sql`)
so the first one can be applied and tested without it.

**What is stored.** At most one JPEG per profile in `friend_avatars`, 4 to
65,536 bytes, with the time it was set. The phone resizes it (a small
square) and removes metadata, including location data, before sending. The
server checks the size, strict base64 and the JPEG signature, and does not
decode or re-encode: it cannot promise the bytes are a real picture, only
that they are small and start like one. Setting is limited to 10 a day per
student. A picture is not moderated beyond report and suspension.

**Who can fetch it.** The owner, and a person who would appear in the
owner's confirmed `friends` list at that moment, by the same relation
rule `list` uses (both confirmed, both active, no block, nobody
suspended). Everyone else gets `{ "jpeg": null }`, the same answer as for a
person with no picture or an id that does not exist, so the action cannot
be used to probe for who uses Smooth. A candidate who has not been
confirmed gets nothing. Turning visibility off or being suspended stops it
being served at once, without deleting it.

**Versions.** The picture's version is the epoch seconds it was set. Each
friend in `list`, `match` and `course` carries it as `avatar`, and the
caller's own is in `status`, so a phone fetches bytes only when a version
is new.

**Deletion.** The table hangs off `friend_profiles` with `on delete
cascade`, so `leave`, `delete-account`, the auth-user cascade and an
operator's delete all remove the picture with no extra code. `avatar_delete`
removes only the picture.

**Deploy.** Apply the second migration after the first (additive,
re-runnable), then redeploy `friends` and `penn-verify` (`status` carries
`avatar`). The migration must come first: with the new code and no table,
`list`, `match` and `status` would answer 500. `delete-account` needs no
change.

**App Store privacy label.** Add User Content → **Photos or Videos**,
linked to the user, used for app functionality, not used for tracking.

### Growth

- **Locked counts.** A signed-up caller who switched visibility off (still
  "off is off both ways") gets `locked` on `list` and `match`: per current
  class code, how many people would be in their friends list if they were
  visible. It runs `list`'s own relation and class rules (`loadRelations`,
  `sharedByFriend`) on the caller as if visible, so blocked, unconfirmed,
  hidden, suspended and hidden-class people are not counted. Numbers only; a
  count of friends per class is the whole teaser.
- **Joined push.** The step that makes a pair mutually confirmed sends the
  earlier confirmer one `friend_joined` push (gated like a boop's). It is
  once per pair because only a candidate's confirm can complete a pair; no
  new table.
- **Invites** are sent by the student from their own phone (their own
  Messages app, a text they send). Contacts who are not on Smooth are never
  sent to the server or stored on it; the list of them is made and kept on
  the phone.

### Kill switch

`LHF_FRIENDS_DISABLED=1` makes both functions answer 503 to everything
except `leave` and `status`. Deletion is never gated, by the switch or by
the version floor.

## Threat model

| Who | What they can do | What stops or limits it |
|---|---|---|
| A stranger with no Penn mailbox | Nothing. Every action needs a verified profile. | The email code. |
| A Penn student, ordinary app | See class codes of people who have their number, whose number they have, and whose name matched. | That is the feature. |
| A Penn student, modified client | Claim any unclaimed number and any name (see "Residual risk"). Skip their own name check. Upload any hashes, up to 12,000 an hour. | Mutuality: an upload reveals nothing unless the target uploaded the attacker's claimed number. One profile per mailbox. Reports show the mailbox. The name lock. |
| Someone guessing a number | Uploading a guessed number's hash returns nothing, whether or not it is registered, unless that person has the uploader's number too. | No enumeration through `match`; `send`, `check`, `profile`, `confirm`, `block` and `report` answer the same for known and unknown targets. |
| Someone who learns a user id | Nothing: ids only act on a current candidate or friend, and say the same thing otherwise. | Checked per action. |
| A leaked upload (a phone's request body) | SHA-256 of a phone number is reversible by trying every number (ten billion for the US: minutes). The upload is the contact list in all but name. | It is never stored or logged; TLS in transit. This is why "hashed" must never be described to students as "anonymous". |
| A leaked database | Emails, names, class codes and the friend graph of opted-in students, in clear. Phone numbers only as HMACs, useless without the pepper. | RLS with no policies (service role only). The pepper lives in function secrets, not the database. |
| A leaked database **and** pepper | Phone numbers recoverable by brute force. | Rotate the pepper: every stored hash becomes useless and students re-enter their number. |
| The operator (us) | Reads everything above. | Policy, not code. `docs/PRIVACY.md` has to say so. |
| A harasser among real friends | A boop a day at most until answered; 30 boops in 24 hours across everyone. | Block (one tap, both ways), report, the emoji list. |
| Three colluding friends | Get a fourth suspended by reporting. | Only people already matched with the target can report; suspension deletes nothing and Olisa lifts it. |

Known weak points, not fixed:

- A friend can ask `course` or `took` about any course code, not only ones
  you share, so a confirmed friend can learn which classes you are in or
  took by asking code by code. `took` has to work this way (planned classes
  exist only on the asker's phone). Hiding a class is the control.
- Hiding a class and replacing past classes are a delete then an insert,
  not one transaction; a request landing between the two can see the old
  list for an instant.
- A refused boop ("waiting") still counts toward the sender's 30 in 24 hours.

- The name is client-sent (above).
- Phone numbers are unverified (above). The free fix is none; SMS was
  refused on cost.
- `enrollments` is written by `sync` from what the phone reports, so a
  modified client can claim any class. It would then show as "in" a class
  to its real friends only.
- Rate limits are per account, and accounts are free (an anonymous account
  plus a Penn mailbox each). The mailbox is the cost.
- The auto-suspend count and the daily caps are read-then-act in places;
  two racing requests can overshoot by one.

## Campus simulation

`bash scripts/friends-campus.sh [--seed N] [--students 300] [--out report.json]`
runs a few hundred invented students through the real `penn-verify` and
`friends` handlers over the in-memory store, following the phone's pass and
spacing rules for an eight-day adoption schedule. No network. It checks, against
its own model of the world: nobody is named without both numbers, nothing
private appears in an answer or a log, blocks, hiding, leaving, taps and nudges
behave, and an unregistered number answers the same as a registered one. It
reports how soon friends appear and what the name check costs; those figures
rest on the model's assumptions about contact books. It exits non-zero on a
violation, and `test/friendsCampus.test.ts` runs a small one.

## Deploy checklist (Olisa; nothing here has been done)

Order matters: the migration before the functions, secrets before the
functions.

1. **Decide** the privacy question below with Marco. Stop here if the
   answer is no.
2. **A sending domain.** Resend only sends to other people from a domain
   you have verified. Pick a domain you control.
3. **Resend account** (free plan): resend.com → sign up → Domains → add the
   domain → add the DNS records it lists at your registrar → wait for
   "verified". Then API Keys → create a key with "sending access" only.
   Keep the key out of chat and out of the repo.
4. **Secrets** (Supabase dashboard → Project → Edge Functions → Secrets):
   - `RESEND_API_KEY`: the key from step 3.
   - `LHF_FRIENDS_EMAIL_FROM`: e.g. `Smooth <codes@your-domain>`.
   - `LHF_FRIENDS_PEPPER`: 64 random hex characters. Make it on your Mac
     with `openssl rand -hex 32` and paste it straight into the dashboard.
     **Never change it casually**: changing it orphans every stored number.
   - Leave `LHF_FRIENDS_PUSH_ENABLED` unset.
5. **Migration**: apply `20261219090000_friends.sql` (the same way
   `course_reviews` went: the Management API's `database/query`, or the SQL
   editor). It is additive and re-runnable. Check: the twelve `friend_*`
   tables exist with RLS on and no policies; `select * from
   public.friend_reports_open` returns no rows.
Then, after the others and before the functions,
   `20261231090000_friend_last_match.sql` (adds
   `friend_profiles.last_match_at`; the new code writes it on every `match`).
5b. **Third migration**: apply `20261220090000_friend_professors.sql` after
   the friends and avatars migrations (adds `friend_past_courses.section` and
   the `friend_course_instructors` cache; additive, re-runnable). Check: the
   table exists with RLS on and no policies. Apply it before deploying the
   `friends` function that reads these columns.
6. **Functions**, in this order:
   `node backend/scripts/deploy-function.mjs delete-account` (so deletion
   knows the new tables first), then `penn-verify`, then `friends`. All
   three with `verify_jwt` on. Check each: `OPTIONS` 204, an unsigned POST
   401.
7. **One real code**: from a test build, verify your own Penn address. If
   no email arrives, read the function log for `email_failed`.
8. **Before any App Store build that has the feature**: update
   `docs/PRIVACY.md` and `docs/site/privacy.html` from
   `docs/FRIENDS_PRIVACY_PROPOSED.md`, the privacy label (below), and the
   review notes (a demo path: App Review cannot get a Penn code).

**Push, later, separately**: an APNs key (developer portal → Keys → Apple
Push Notifications service; one for production, one for sandbox), the
`LHF_APNS_*` secrets the Sweeper wake already documents (Known gaps in
`CLAUDE.md`), Push Notifications enabled on the App ID, then
`LHF_FRIENDS_PUSH_ENABLED=1`.

## App Store privacy label, if this ships

Today the label declares almost nothing. With this feature, all "linked to
the user", "app functionality", "not used for tracking":

- Contact Info → **Name**
- Contact Info → **Email Address**
- Contact Info → **Phone Number** (collected as a keyed hash; Apple's
  definition still counts it)
- **Contacts** (the address book, hashed, used for matching and not stored;
  Apple counts access as collection)
- User Content → **Other User Content** (boops), and the **courses** a
  student is in and took, shared with their matched contacts (closest
  category: "Other Data")
- Identifiers → **Device ID**, only once push is on (the APNs token)

The app also needs `NSContactsUsageDescription`, and App Review 1.2's
four: a way to report, a way to block, a filter or limit on what can be
sent (the emoji list), and a published contact.

## The privacy decision

Smooth's line to students has been "the student's own data stays
on-device" and "anonymous account". This feature needs the server to know
who an opted-in student is and who their friends are. Three things to
decide together, before a deploy:

1. **Is that trade acceptable at all**, and how is it said? Decided by the
   owner on 2026-12-19: friends is **on by default at the end of setup**,
   with the switch shown on the setup screen and one tap to turn it off
   (the server default stays off until the phone sends it). The honest
   sentence is "if you leave friends on, Smooth's server keeps your name, Penn email, a scrambled form
   of your number, your class list and who your friends are, until you
   leave." The posture paragraph at the top of `CLAUDE.md` and
   `docs/PRIVACY.md` both have to change in the same commit as the launch.
2. **The name source**: ship with the Canvas name and its residual risk,
   or wait for Penn Labs or Penn ISC to give a signed one.
3. **Unverified phone numbers**: accept squatting and handle it by report,
   or revisit SMS for this one step.
