# Calendar sync

Started 2026-12-19 on `claude/calendar-sync-2026-12-19` (off `olisa/degree-tab`).
Three students Olisa interviewed asked for this unprompted: one copies exam
dates into Apple Calendar by hand every semester, one maps class times into
Google Calendar by hand, and one warned that homework on his calendar would
make him ignore all of it. So exams are the default, classes are the one
optional extra, and assignments are not offered.

## What it does

Menu → Calendar. The student connects Apple Calendar or Google Calendar and
picks **off / exams / classes + exams**. Smooth creates one calendar named
"Smooth" there and writes only into it, from the phone. Nothing passes through
Smooth's servers.

- **Exams** are exactly the dashboard's exam cards, after its own
  deduplication, from today on. A date with no time is an all-day event. A
  Registrar final carries its room and end time.
- **Classes** are the student's own sections as weekly repeating events for
  the term (Penn only, and only once the term's dates are bundled; see Open).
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

Still Olisa's, in the console's **Audience** page:

- **Add each beta friend's Gmail** under Test users (and Marco's). Only
  listed users can connect while the status is Testing; anyone else gets
  Google's "access blocked" page.
- **Publishing.** The page says the Branding page must be completed first
  (it wants a homepage and privacy policy link). Why it matters: Google's
  documentation says an external app in Testing gets refresh tokens that
  expire after 7 days (not re-checked on 2026-12-19). If so, each tester
  sees "reconnect to keep your calendar updated" weekly until the app is
  published. The scope being non-sensitive suggests publishing needs no
  heavy review; not confirmed.
- Until then Google shows a "Google hasn't verified this app" screen once,
  with **Continue** behind "Advanced".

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
2. Switch to "classes + exams" (once term dates are bundled): the week fills
   with repeating classes.
3. Move an exam's date (edit date on its card): the event moves and there is
   still one of it.
4. Disconnect → remove: the Smooth calendar is gone and nothing else changed.
5. Google: connect google calendar → pick the account → Continue → Allow.
   A "Smooth" calendar appears in Google Calendar with the same exams.

## Open

- **Penn's term dates.** The app holds no academic calendar: no first or last
  class day, no breaks. Repeating classes need them. Until Olisa picks a
  source, "classes + exams" is not offered.
- App Store privacy label and `docs/appstore/REVIEW_NOTES.md`: calendar access
  is new. Notes for Olisa and Marco are in `ROADMAP.md`.
