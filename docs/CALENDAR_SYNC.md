# Calendar sync

Started 2026-12-19 on `claude/calendar-sync-2026-12-19` (off `olisa/degree-tab`).
Three students Olisa interviewed asked for this unprompted: one copies exam
dates into Apple Calendar by hand every semester, one maps class times into
Google Calendar by hand, and one warned that homework on his calendar would
make him ignore all of it. So exams are the default, classes are the one
optional extra, and assignments are not offered.

## What it does

Menu → Calendar. The student connects Apple Calendar or Google Calendar and
switches on **exams**, **classes**, or both. Smooth creates one calendar named
"Smooth" there and writes only into it, from the phone. Nothing passes through
Smooth's servers.

- **Exams** are exactly the dashboard's exam cards, after its own
  deduplication, from today on. A date with no time is an all-day event. A
  Registrar final carries its room and end time.
- **Classes** are the student's own sections as weekly repeating events for
  the term (Penn only). The term's dates are bundled from Penn's published
  calendar in `PennTermDates` and need a new entry each year. Only Canvas
  sites of that term get events, so nothing is written between terms.
- A moved exam updates its event. A dropped one is deleted. An exam whose day
  has passed is left alone.
- Disconnect asks once, then removes the Smooth calendar and forgets the
  tokens and the id map.
- Preview and demo data never write to a real calendar.

## How it is built

| Piece | Where |
|---|---|
| Choice, event drafts, builder, planner (pure, tested) | `LowHangingFruitKit/Sources/LowHangingFruitKit/CalendarSync/` |
| Google sign-in maths and request bodies (pure, tested) | same folder, `GoogleCalendarOAuth.swift`, `GoogleCalendarRequests.swift` |
| The two backends behind one protocol | `LowHangingFruitUI/CalendarBackend*.swift` |
| Google tokens, Keychain, this-device-only | `LowHangingFruitUI/GoogleCalendarTokenStore.swift` |
| The pass and its state | `LowHangingFruitUI/AppState+CalendarSync.swift` |
| The page | `LowHangingFruitUI/CalendarSyncPage.swift` |
| Flags | `FeatureFlags.calendarSync`, `FeatureFlags.googleCalendar` |

The planner takes the events Smooth wants and the map it stored last time
(key → calendar event id and a content hash) and returns creates, updates and
deletes. It only ever names event ids it stored itself, which is what keeps
Smooth out of every other calendar.

The pass runs after each foreground refresh and when the choice changes. It
never runs from a background wake.

**Apple** needs full calendar access, because write-only access cannot read or
change even Smooth's own events. Smooth still touches only its own calendar.

**Google** uses the scope `https://www.googleapis.com/auth/calendar.app.created`
("Make secondary Google calendars, and see, create, change, and delete events
on them"). Checked on 2026-12-19 against Google's reference pages: it is
accepted for creating, reading and deleting the calendar and for inserting,
updating and deleting events. Smooth cannot see the student's other calendars
with it. Sign-in is OAuth with PKCE in the system browser sheet; there is no
client secret and no Google SDK.

## Google Cloud setup: done 2026-12-19

Project `smooth-518204` ("Smooth") in Olisa's Google account. Done that day,
the last three steps by the session in Olisa's Chrome at his ask: Calendar API
enabled; consent screen External, status **Testing**; the one scope
`calendar.app.created` (Google lists it under **non-sensitive** scopes); one
test user, Olisa's Gmail; an iOS client "Smooth iOS" (bundle
`com.lhf.lowhangingfruit`, App Store ID `6783911002`, Team ID `24A3TDB277`).
Its client id is in `GoogleCalendarConfig.clientID` and
`FeatureFlags.googleCalendar` is on. No URL scheme is registered:
`ASWebAuthenticationSession` takes the callback scheme itself. Google says a
new client can take from five minutes to a few hours to work.

**Published the same evening.** Olisa's Penn Google account was refused
("Access blocked … can only be accessed by developer-approved testers"), he
said it has to work for everyone, and the session finished Branding and
pressed **Publish app** at his ask:

- Branding: home page `https://marcomercader.github.io/lhf-support/`, privacy
  policy `https://marcomercader.github.io/lhf-support/privacy.html` (the two
  links the App Store listing uses), authorized domain
  `marcomercader.github.io`. No logo: uploading one makes Google require
  verification.
- Audience: **In production**. The Verification Center reads "Verification
  is not required since your app is not requesting any sensitive or
  restricted scopes". Any Google account can now connect; "Back to testing"
  on the Audience page undoes it.
- Before publishing, both test users (his Gmail and his Penn address) were
  listed; the list no longer matters.

**Owed: the live privacy page does not mention calendar sync yet.** It is
Marco's GitHub Pages site (`marcomercader/lhf-support`). The section is
written in `docs/site/privacy.html` and `docs/PRIVACY.md` on this branch;
Marco has to publish it. Google's user-data policy expects the policy linked
from the consent screen to say what the app does with Google data, and that
link is live now.

Unknown until tried: whether Penn's Google Workspace lets Penn accounts
grant a third-party app, and whether Google still shows an "unverified app"
screen for a published app with only a non-sensitive scope.

The steps as they were followed, for the record:

1. Open <https://console.cloud.google.com> signed in as the Google account
   that should own the project.
2. Project picker (top) → **New project** → name it `Smooth` → **Create**.
   Make sure it is selected.
3. Menu → **APIs & Services** → **Library** → search `Google Calendar API` →
   **Enable**.
4. Menu → **Google Auth Platform** (older consoles: APIs & Services → OAuth
   consent screen) → **Get started**.
   - App name: `Smooth`
   - User support email: yours
   - Audience: **External**
   - Contact email: yours → **Create**.
5. **Data Access** → **Add or remove scopes** → paste
   `https://www.googleapis.com/auth/calendar.app.created` under "Manually add
   scopes" → **Add to table** → **Update** → **Save**.
6. **Audience** → **Test users** → **Add users** → add your own Gmail,
   Marco's, and each beta friend's. Up to 100.
7. **Clients** → **Create client** → Application type **iOS**.
   - Name: `Smooth iOS`
   - Bundle ID: `com.lhf.lowhangingfruit`
   - App Store ID: `6783911002`
   - Team ID: `24A3TDB277`
   - **Create**.
8. Copy the **Client ID** into `GoogleCalendarConfig.clientID`.

## Phone test

1. Menu → Calendar → apple calendar → Allow. Leave it on "exams". Open
   Apple's Calendar: a "Smooth" calendar holds the finals, with rooms.
2. Turn on "classes" (once the term's Canvas sites exist): the week fills
   with repeating classes.
3. Move an exam's date (edit date on its card): the event moves and there is
   still one of it.
4. Disconnect → remove: the Smooth calendar is gone and nothing else changed.
5. Google: connect google calendar → pick the account → Continue → Allow.
   A "Smooth" calendar appears in Google Calendar with the same exams.

## Open

- **Classes have not been seen on a phone.** Spring 2027 sites are the
  first chance; check the week fills in January.
- App Store privacy label and `docs/appstore/REVIEW_NOTES.md`: calendar access
  is new. Notes for Olisa and Marco are in `ROADMAP.md`.
