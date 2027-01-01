# Friends in your classes: proposed privacy text

**Proposed, not live.** Nothing here is deployed, and `docs/PRIVACY.md` says
nothing about it on purpose: the live policy must not promise or describe
what does not exist. When the feature ships, this section goes into
`docs/PRIVACY.md` and `docs/site/privacy.html` in the same commit as the
release, and the sentences marked "changes" replace what is there now.
2026-12-19.

## Changes to what the policy says today

- "Every Penn install talks to the backend through an anonymous account: no
  email, no password, no name" stays true for everyone who has not turned on
  friends, and needs the words "unless you use friends" after it.
- "Your name never leaves the phone" needs the same exception.
- The list of what the server keeps gains the section below.

## The section

### Friends in your classes (on when you finish setup, off in one tap)

Friends shows you which people in your contacts are in your classes, or
took a class you are taking or planning. It is on when you finish setting it
up, with the switch on that screen so you can turn it off in one tap, and it
is for Penn students only. When it is off, you see only a count of friends
per class, never who they are.

**What you give us if you leave it on**

- Your Penn email address. We email it a code once, to check you are a Penn
  student, and keep the address so one person has one profile and so we can
  act on a report.
- Your name, as Canvas shows it.
- Your phone number, scrambled. Your phone turns the number into a code
  before sending it, and our server scrambles that again with a key only
  the server has. We cannot text or call you, and we never see the number
  as digits. We do not check that the number is yours.
- Your year, if you type one.
- The classes you took, read from Canvas on your phone: course code and
  term, and the section number of each (stored so the app can tell a friend
  they had your professor; it is never shown).

We already keep which Canvas courses your account is in, without knowing
who you are. Turning on friends connects that list to your name.

**Your contacts**

If you allow it, your phone sends scrambled forms of the phone numbers in
your contacts so we can find the ones who use Smooth. A scrambled number is
not anonymous: someone with enough computing time could turn it back into a
number, so we treat the list as if it were your contacts. We use it for the
one request and do not keep it. We keep nothing about a contact who does
not use Smooth, and nothing unless they have turned friends on. Names in
your contacts never leave your phone: your phone, not our server, checks
that a name matches.

For a contact who does use Smooth, we keep one fact: that you have their
number. They are shown to you only if they also have yours.

**What friends can see about you**

Your name, your year, the classes you share, and the classes you took that
they are taking or planning: course code, course name and term. Never a
time, a room, a section, a grade, your work or your email. You can hide any
class. A friend is someone who has your number, whose number you have, and
whose name matches your contact for them.

If the names do not match (you saved them as "Roomie"), Smooth asks you: it
shows you their name from Penn beside the name you saved, and you answer
yes or no. This only happens between two people who have each other's
numbers, so they already see each other's name to that extent. The name you
saved stays on your phone, in the app's own friends file; it is never sent
to us.

**Inviting people**

Inviting someone opens your own Messages with a text that you send. We do
not send it and we do not see it. The list of contacts who are not on Smooth
is made and kept on your phone; those contacts are never sent to our server.

**Boops**

A boop is one emoji from a short list. We keep only the latest boop between
two people, not a history.

**A profile picture**

You can add a picture, and it is optional. Your phone shrinks it and removes
any location data from it before it is sent. Only friends who can already
see you can see it. Remove it, or leave friends, and it is deleted.

**Blocking and reporting**

You can block anyone you are matched with; neither of you sees the other
again. A report sends us your reason and what you wrote, and we can see the
Penn email of the person reported. We may hide a profile that is reported.

**Turning it off, and leaving**

Turn off "show me to my contacts" and you disappear from everyone's lists
at once, and we delete the list of classes you took. "Leave friends"
deletes everything in this section: your email, name, scrambled number,
matches, boops, blocks and reports, and other people's records about you.
Disconnecting Canvas does the same. Your account goes back to being
anonymous.

Two things stay after you leave, so that leaving and rejoining cannot be
used to undo them: if you blocked someone or someone blocked you, and if
your profile was suspended after reports. We keep each as a scrambled code
made from the Penn email addresses involved, with no name, number or class
attached, and delete it after two years.

**Notifications**

If you allow notifications for boops, we keep your phone's notification
address (a device token) to send them, and delete it when you leave.

**Who else gets it**

The company that sends the code email (Resend) receives your Penn email
address and the code. Apple delivers notifications. Nobody else.
