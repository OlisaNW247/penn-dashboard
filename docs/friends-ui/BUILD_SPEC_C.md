# Friends, direction C: the build spec for the phone

2026-12-19. Olisa picked **C, "the class is the place", with A's blue line
in the opened card** ("C, as recommended"). Marco's word is not recorded
yet. **Built the same day** behind `FeatureFlags.friends = false` and seen in the
simulator on sample data; `CLAUDE.md` → Known gaps, first entry, says what is
and is not verified, and where the build departed from this spec. The mockups are `docs/friends-ui/index.html`
(row C, and A2 for the line); the server contract is `backend/PROTOCOL.md`
→ "Friends"; the design and the privacy decision are
`docs/FRIENDS_BACKEND.md`.

**Two things stand between this spec and a student**: the backend is not
deployed, and the privacy decision is not made. So the phone work is built
behind a flag that is off, against sample data, and switched on only after
both.

## The idea in one paragraph

There is one new surface, the **class sheet**. Tapping a class code
anywhere (a card's code, a row in the class filter, a row in the degree
Schedule) opens it: who is in this class now, who took it, a boop button
beside each name, and "show me in this class". Everything else is a small
hint that leads there: a count after the code on a card ("CIS 1210 · 2"),
a people count on a degree row, one blue line in the opened card. A friend
has a sheet too, organised by class. Your own settings are one page,
"Friends", under Menu.

## Guard

- `FeatureFlags.friends = false` (`LowHangingFruitUI/FeatureFlags.swift`),
  with the usual comment block. `AppState.friendsAvailable`: the flag, a
  Penn install past onboarding, a backend client, or fixture data (the
  `degreeAdvisorAvailable` shape in `AppState+DegreeAdvisor.swift`).
- Preview and demo show invented friends from `SampleData` and make no
  request. `-LHFDemoData -LHFFriendsDemo` forces the feature on for a DEBUG
  launch with the flag off, so the screens can be seen before a deploy.
- Nothing runs from a background wake.

## Kit (pure, tested first)

New folder `LowHangingFruitKit/Friends/`:

| File | What |
|---|---|
| `PhoneNumber.swift` | `PhoneE164.normalize(_:defaultRegion:)`: digits only, a leading `+` kept, a 10-digit number gets `+1`, 11 digits starting with 1 gets `+`, anything else under 8 or over 15 digits is nil. US-first on purpose (Penn); no library. `PhoneE164.hash(_:)`: lowercase hex SHA-256 of the E.164 string (CryptoKit). Pin a vector the Deno tests also pin. |
| `FriendNameCheck.swift` | The phone's half of the anti-impersonation rule. `matches(contactGiven:contactFamily:verifiedFirst:verifiedLast:)`: fold case and diacritics, strip punctuation; true when the first names are equal, or one is a prefix of the other of 3+ letters ("Max" / "Maxwell"), or the contact's whole name contains the verified first name as a word. A contact card with no name at all never matches. Table-tested; the wrong version is comparing last names (contacts are saved as "maya econ"). |
| `FriendsWire.swift` | Codable request and response types for both functions, decoded leniently element by element (the `AgentDraftList` lesson). |
| `FriendsState.swift` | `FriendsSnapshot` (candidates, friends, boops), `classCount(for code:)`, the boop state words, `FriendsCache` (a JSON file, names and codes only, cleared on leave and disconnect). |
| `PastCourses.swift` | Turns Canvas's concluded courses into `(code, term)` with `CourseCode.parse`, dropping non-classes with `NonClassCanvasSite`. |

## UI

| Piece | Where | Notes |
|---|---|---|
| `FriendsClient` | new, beside `BackendClient.swift` | one method per action; `X-Smooth-Version` is already sent by `BackendClient`. |
| `AppState+Friends.swift` | new | `friendsPass()`: foreground only, from `ContentView.refresh()` and the launch task after the snapshot passes, at most every 10 minutes (`AgentPassRules.shouldStart` is the pattern). It reads contacts if allowed, hashes, calls `match` in batches of 1,000 (a full run at most daily, else `list`), runs `FriendNameCheck` on each candidate against the matching contact card and calls `confirm`, or keeps a "is this them?" question when the names disagree (`reject` only when the student says no, or the card has no name), uploads past classes when they changed, and publishes `friends: FriendsSnapshot`. Every failure is silent. Disconnecting Canvas calls `leave` and clears the cache. |
| Contacts | `CNContactStore` | asked only from the setup step, never at launch. `NSContactsUsageDescription` in **both** `project.yml` and `App/Info.plist`, with a plist test (the `VoiceDictationTests` pattern). Only phone numbers and names are read; names never leave the phone. |
| `ClassSheet.swift` | new | mock C2. Header: code in the class's accent ink, course name. "here now · n" rows (initials squircle in the class-neutral cobalt fill, name, boop button or "booped 👋"), "took it · n" rows with the term, then "show me in this class" (writes `settings.hiddenCourses`). Before setup it is mock C1: the same sheet with three rows (penn email, your number, contacts) and the switch. Data: `course` for a current class, `took` for a planned one. |
| Card hint | `AssignmentCardView.swift:247` | after the course code, "· 2" in the muted ink when `friends.classCount > 0`. The code becomes a button opening the class sheet. Nothing else on the collapsed card changes. |
| Opened card line | `AssignmentCardView.swift` | A's line under the full date: "maya, jordan are in this class" (two names then "+3"), cobalt ink, opens the class sheet. |
| Class filter | `ClassFilterMenu` | the count after each class; no new row. |
| Degree rows | `DegreeTermBlock.swift` | mock C3: a small people glyph and count at the right of a row, before the difficulty figure, from one `took` call for the term's codes. Tapping it opens the class sheet in "took it" mode. Planned rows keep their weight and opacity. |
| Degree chat | `DegreeConversationView.swift`, `AppState+DegreeAdvisor.swift` | "who took cis 2400?" is answered **on the phone**, with no model call: a pure matcher (`FriendsQuestion.codes(in:)`: "who took", "who's in", "anyone in", plus a course code) builds the answer line and name chips from the snapshot. Friends' names are never added to the document sent to `degree-advisor`: that would send them to a model, which the proposed privacy text does not allow. |
| `FriendSheet.swift` | new | mock C4: name, year, boop; "with you now" and "took what you're planning" as class rows that open the class sheet; block, and report with the four reasons. |
| Boops | `ContentView` | mock C5: one dark bar above the tab bar for the newest pending boop, "maya booped you 👋 · CIS 1210 · boop back"; a tap sends the same emoji back, a swipe dismisses and calls `boops_seen`. Sending is one tap on a boop button (👋), a long press opens the six-emoji row. A local notification is NOT posted for a boop found on open; push arrives only once APNs exists. |
| `FriendsPage.swift` | Menu → Friends (`DashRoute.friends`) | mock C6: the switch, per-class toggles drawn like the Alarm page's class rows, "classes you took", friends, blocked, "leave friends" behind a confirmation. Above the friends lists, only while there is one, "is this them?": at most three rows like `"Roomie" · Ben Carter` with yes and no (`FriendsNameQuestion`). Add by link or QR is not built: no row for it. |

## Copy

Lowercase, the fewest words, every string in one `FriendsCopy` enum with a
pin test. Fixed strings: "show me to my contacts", "class names only. never
times or rooms.", "see who's in this class", "from your contacts. nobody to
add.", "here now", "took it", "boop", "boop back", "show me in this class",
"leave friends". No sentence says "anonymous" or "hashed".

## Order of work

1. Kit files with tests (`swift test --no-parallel`, alone on the Mac).
2. `FriendsClient` against a `URLProtocol` stub; `AppState+Friends` against
   a fake client.
3. Class sheet and the card hint, on demo data, looked at in the simulator.
4. Degree rows and the chat matcher.
5. Friend sheet, boops, the Friends page, block and report.
6. Setup inside the class sheet, contacts permission, the plist strings.
7. The iOS `xcodebuild`, then Olisa's phone with `-LHFFriendsDemo`.
8. Only after the deploy and the privacy decision: one real code, two real
   phones, then the flag, `docs/PRIVACY.md`, the label and review notes in
   the release commit.

## Open questions for Olisa and Marco

- Marco's agreement on C.
- Whether a hidden student should still see friends (today: no).
- The boop emoji: one tap sends 👋; is that the right default?
- App Review needs a demo path, since a reviewer cannot receive a Penn
  code: the sample friends in preview mode are the proposal.
