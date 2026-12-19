# Privacy Policy — Low Hanging Fruit (LHF)

_Last updated: 2026-12-19_

Low Hanging Fruit ("LHF", "the app") is a personal academic dashboard that shows
your Canvas assignments and deadlines in one place. This policy explains what
the app does with your information.

**In short:** your grades and your Canvas/Gradescope logins stay on your
phone. Your list of work stays there too, with three exceptions described
below: a summary of it, including which items are done, goes with each
question you ask "the tree"; if you pair the Smooth Chrome extension, it
travels end-to-end encrypted between your own phone and your own laptop,
where we cannot read it; and if you turn on iCloud sync, it goes to your own
iCloud. (A "connected agent" option that would keep your list of work, never
grades or your name, readable on our server for an AI assistant you connect
is described below, but it is switched off in this build.) Course materials — syllabi, course pages, assignment descriptions,
files the instructor attached to assignments (PDFs only), announcements — are pooled with classmates in the same Canvas course, so
everyone shares one copy instead of each of you re-fetching it. Questions you
ask "the tree" are answered by an AI model running on our server. The
question and the answer are not stored by the server. Chat history is saved
locally on your device so you can reopen conversations; a small server record of each request (when,
which model, how long, how many tokens, never the text) is. Deleting the app
does not remove everything it saved on the phone: see "Deleting your data".

## What stays on your phone

- **Chat history.** Questions, answers, and their source links are saved locally
  in the app’s storage, grouped by Canvas school. Opening an old chat lets you
  continue it. History is not added to Smooth’s iCloud or paired-laptop sync,
  though local app data may be included in normal device backups. Removing
  the app removes this local history. Preview conversations stay in memory
  and are not mixed into your saved history.

- **Your Canvas and Gradescope logins.** You sign in through each service's own
  web page inside the app. Session cookies and your Canvas calendar feed URL
  are stored in this device's Keychain (the Sweeper keeps one more copy of
  the Canvas session cookies there; see "A wake-up call for the Sweeper"
  below). For Penn Canvas, the sign-in screen
  explains that Smooth also saves the PennKey credentials you submit after a
  successful connection, to reconnect automatically. Gradescope and other
  schools' passwords are not captured. See "Automatic Canvas reconnection" below.
  iOS keeps Keychain items when an app is deleted, so these can outlast the
  app; see "Deleting your data" below.
- **Your grades, completions, and submission state.** What you've turned in,
  what you've checked off, any grade the Grade Watcher has observed — all of it
  is kept on this phone. Grades and scores are never sent to our server. Three
  things carry part of it off the phone, and only these: whether each item is
  done (never a grade) goes to our server in the summary sent with each
  question to "the tree" (see "What is sent to our server"); completions go,
  end-to-end encrypted, to a laptop you pair (see "The Chrome extension"); and
  if you turn on iCloud sync, your record of each item, including the score
  you earned on it, goes to your own iCloud (see "iCloud sync").
- **Your work list and your name.** Assignments you add yourself, due-date
  edits, reminder settings, and the first name you enter never go to our
  server, with one opt-in exception for the work list and your own tasks
  described under "Connecting an AI assistant" (never your name; not in
  this build). The work Canvas and Gradescope give you is the exception: its titles
  and due dates are in the summary sent with each question you ask "the tree"
  (see "What is sent to our server"), though your own tasks and your due-date
  edits are not. Your own tasks and due-date edits are shared, encrypted, with
  a laptop you pair (below). With iCloud sync on, your own tasks and your
  per-class settings go to your own iCloud (below). Your name is never part of
  either sync, and your reminder settings are never part of the laptop's.
- **The widget snapshot.** A small "next due" summary written to a private
  container shared only between the app and its widget on your device.
- **The announcements list.** The megaphone on the dashboard lists your
  classes' Canvas announcements from the last 60 days. For that the app keeps
  each one's title, class, date, link and a short preview in a file on this
  phone. That file is never uploaded, and disconnecting Canvas deletes it.
  For a class that uses Ed Discussion, the list also shows that class's Ed
  announcements and pinned posts, and an instructor's or TA's post while it
  still matters, taken from the course material already on your phone
  (described below); showing them makes no new request and sends nothing.
  Which posts stay listed is decided on this phone: a post leaves once what
  it was about is over, or once every task found in it is done. For that the
  app keeps, per post, a short note of what kind of post it is and until when
  it matters (see "AI assist" below). The note stays on this phone, is never
  uploaded, and disconnecting Canvas deletes it. Whether you finished a task
  is never sent anywhere to make this decision.
- **Tasks found in announcements.** When an announcement says to do
  something by a date (and, for a class that uses Ed Discussion, when an Ed
  announcement or pinned post does), the app turns it into a card on your
  list. The card and a task you check off stay on this phone with the rest of
  your work list, and a task leaves your list once its date has passed. The
  only thing that can leave the phone is the post's text, and only if AI
  assist is on (see "What is sent to our server").
- **Due dates you change.** If you edit an assignment's due date, the new
  date is saved on this phone and used for your list, your reminders and the
  widget. It is never uploaded in readable form (only inside the encrypted
  sync with your own paired laptop): a question you ask "the tree" is sent
  with the date Canvas or Gradescope gave, not the one you set.
- **Your voice.** The mic in "the tree" turns what you say into text on
  this phone, with Apple's on-device speech recognition. The audio never
  leaves the phone and is not kept; only the text you then choose to send
  goes anywhere. On a phone or language where on-device recognition is not
  available, the mic is simply not shown rather than sending audio to a
  server.

## iCloud sync (optional, off by default)

Menu → settings (the menu at the top right of the home page) → sync has a switch, "sync between my devices". It is off until you
turn it on, and it takes effect the next time you open the app. With it on,
the app keeps two things in your own iCloud account, using Apple's CloudKit
and iCloud key-value storage, so your other devices signed in to the same
Apple ID (a Mac running Smooth, for example) see them:

- **Your record of your work.** For each item: its class, title, due date and
  link, where it came from, whether you checked it off or it was turned in
  (and when), the score you earned and its maximum when Canvas or Gradescope
  has given one, and the tasks you added yourself.
- **Your per-class settings.** The names you gave classes, which classes are
  hidden or deleted, each class's reminder choices, and the app's per-class
  choices about course content.

It does not carry your name, your Canvas or Gradescope logins, cookies,
calendar feed address or saved PennKey password (those stay in each device's
own Keychain and are never synced), your grade history over time, or due
dates you changed.

This copy lives in your iCloud, under your Apple ID, with the protection
Apple gives iCloud data. It does not pass through our server, and we cannot
read it. Turning the switch off stops new changes going up; it does not
delete what is already in your iCloud, and neither does deleting the app. You
can remove it in iOS Settings → your name → iCloud → Manage Account Storage.

## Calendar sync (optional, off until you connect a calendar)

From Menu → Calendar you can have Smooth put your exams, and if you choose,
your class meetings, on Apple Calendar or Google Calendar.

- **What goes there:** each exam's class, name, day, time and room, and, only
  if you pick "classes + exams", your own sections' weekly meeting times and
  rooms. Assignments never go on your calendar, and neither do grades, your
  name or anything else about you.
- **Where it goes:** into one calendar named "Smooth" that the app creates in
  the calendar you picked. With Apple Calendar that calendar is in your
  iCloud if you use iCloud for calendars, otherwise on this phone. With
  Google Calendar it is in your Google account, and this phone sends the
  events to Google directly.
- **Our server is not involved.** Nothing about your calendar passes through
  or is stored by us.
- **Your other calendars:** Smooth does not read, change or delete them. iOS
  only offers apps full calendar access or add-only access, and add-only
  cannot move an exam whose date changed, so Smooth asks for full access and
  uses it only on the events it created, in its own calendar. On Google,
  Smooth asks only for permission to manage calendars it created itself; it
  cannot see your other Google calendars.
- **What Smooth does with Google data:** the only Google data it handles is
  the "Smooth" calendar it created and the events it wrote there. It uses
  them only to keep that calendar up to date, and does not share, sell or
  use them for anything else.
- **The Google sign-in** happens on Google's own page. The access it grants
  is kept in this phone's Keychain, this-device-only, never synced, and never
  sent to us.
- **How to stop it:** Menu → Calendar → disconnect, which offers to remove
  the Smooth calendar and forgets the Google access. Disconnecting Canvas
  does the same. You can also remove Smooth's access in iOS Settings →
  Privacy & Security → Calendars, or in your Google account under
  third-party access.
- **Preview mode** never writes to a calendar.

## Automatic Canvas reconnection

Staying connected is part of signing in to Penn Canvas with Smooth; there is
no separate "stay signed in" choice or second password entry.

- **What is captured:** the username and password submitted on the verified
  PennKey login form. Smooth holds one pair in memory while Canvas verifies
  the session, for at most ten minutes. It does not record keystrokes or Duo
  codes. Cancelled, failed, or expired attempts release the temporary pair.
- **When it is saved:** only after Canvas successfully connects. The login
  screen explains this before you enter your credentials.
- **Where:** the iOS/macOS Keychain, encrypted at rest, this-device-only,
  never synced to iCloud or other devices. Credentials are never logged,
  written to preferences, or sent to Smooth's servers.
- **Use:** to fill Penn's own HTTPS login page when Canvas requires a new
  session. Duo approval may still be required. A rejected stored password
  stops automatic retries and asks you to reconnect or update the password.
- **How to remove it:** disconnect Canvas under Menu → classes. This removes the saved
  credentials and stops automatic reconnection.
- **SSO and other schools:** if a login succeeds without submitting a PennKey
  password, Smooth can retain the session but cannot manufacture a saved
  password. Other institutions continue using their existing session handling.

## Degree progress (Penn, since v12)

Smooth can show where you stand in your degree, and where you would stand in
another program. It does this by opening Penn's own Path@Penn page inside the
app, out of sight, signed in as you the same way it reconnects to Canvas (the
PennKey saved on this phone, typed only into Penn's own sign-in page, and your
Duo approval when Penn asks for one), and asking that page for your degree
audit.

- **What is read:** the degrees on your record (the codes for level, degree,
  college, program, major, concentration, minor and catalog term) and Penn's
  audit of the one you select: its requirement blocks, how complete each is,
  the courses that count toward each (code, title, credits, whether you are
  registered for it now) and the options still open. For a "what if", the
  same for a program you pick from Penn's public list of programs, run by
  Penn's audit against your own record. Since 2026-11-11 also which
  semester each of your courses belongs to (the course code under its term,
  for semesters you finished and the ones you are registered in), so the
  semester table can lay them out. Since 2026-12-20 also which section of
  each course you are registered in (Penn's reference for the section,
  beside the course code). Nothing else from those records is taken: not the
  credit, a status or a grade.
- **What Penn's page sends to Penn:** what it sends when you use Path@Penn in a
  browser, which includes your registered, cart and planned courses so the
  audit can count them. That exchange is between Penn's page and Penn. Smooth
  adds nothing to it and sends none of it anywhere else.
- **What never leaves Penn's page:** the sign-in token, Penn's id for you,
  your name, your pronoun, your shopping cart and Penn's own planner, and
  the audit as Penn draws it, which is the one place a grade could appear. Smooth takes
  out only the fields listed above, so your grades and GPA are never read.
  Nothing is saved in the Keychain for this. So that you are not asked to sign in to Path@Penn each time Smooth opens, Penn's page keeps its sign-in token in a cookie in that page's own storage on this phone for up to 23 hours (since 2026-12-12), the way a browser would; Smooth's own code never reads it, and it is deleted when you disconnect Canvas. While Smooth is open it also asks Penn's page to make Penn's own keep-alive request, at most every 30 minutes.
- **Where it stays:** on this phone, in a file in the app's own storage.
  Nothing about your degree goes to a paired laptop, to iCloud or to "the
  tree", and nothing goes to our server unless you use "plan with ai"
  (next).
- **Your registered sections go to our server (since 2026-12-20; not in a
  released build, and nothing is sent until the server half is switched
  on):** for this term and the terms ahead, the course codes you are
  registered for and Penn's reference for each section, under the anonymous
  account, with no name, id, grade or credit. Our server uses them to look
  up when and where those sections meet from Path@Penn's public course
  search, which it asks by course code only, and keeps both so Smooth can
  show and sync your class times before a term's Canvas sites exist. They
  are replaced each time your registration changes and deleted when you
  disconnect Canvas.
- **Plan with AI (the other time degree data leaves the phone):** the degree
  screen is a conversation that can answer questions about
  your audit and add, move or remove courses in your plan. Each message you
  send there goes to our server with a text summary of what the screen
  shows: your degrees (program and major codes and names), Penn's
  requirements and how complete each is, the course codes and titles you
  have taken, are registered for and have planned, by semester, the options
  Penn lists as still open, the names of the concentrations and majors
  you could switch to (Penn's public list), and the earlier messages of
  that chat. If you ask it to plan toward one of those, the phone asks
  Penn for that "what if" audit, as the what-if tab does, and sends that
  too. It is
  sent under the same anonymous account as "the tree", without your name,
  your Penn id, a grade or a GPA (Smooth never reads those). Our server
  passes it to a language model to write the answer and **stores none of
  it**: not the question, the summary or the answer; only the per-day
  request count every "tree" question also adds to. Nothing is sent until
  you send a message, or tap a chip or a step on the stairs, which asks the same way, or (since 2026-12-12) tap a major you have tried in the Sandbox that has no schedule yet, or (since 2026-12-13) "make a plan" on a program you opened from the Sandbox's browse list, which asks for one the same way, once, and keeps the schedule on the phone; the page's first lines (where you are, what is open) are written on the phone. Since
  2026-11-27 it is also sent when you tap "plan the rest" or "check with the planner" on the degree screen, and when
  you close the advisor questions after changing an answer (the planner
  then runs again with your answers); in those cases no message is
  typed, and what is sent is the same as for a message. If you
  never use it, nothing about your degree leaves the phone. Changes the
  chat makes to your plan can be undone with one tap. The conversation is kept on this phone until the term ends or you disconnect canvas. When the chat picks a
  course for a requirement Penn describes only in words, our server checks
  that the course exists by asking Penn Labs' public course catalogue
  (penncoursereview.com) for that course code alone; nothing about you goes
  with it. Since 2026-11-16 a message also carries the audits themselves, in
  the form the app keeps them (the same requirements, course codes and
  semesters listed above, nothing more), so that a planning program on our
  server, not the language model, can work out the plan; to do that the
  server asks Penn Labs' catalogue and Penn's public CIS elective list for
  course, subject and requirement-attribute codes, and nothing about you
  goes with them. Since 2026-11-26 the server also
  reads Penn's public rules for your programs, which Smooth keeps as files
  on GitHub; the request names the program (for example the computer
  science BSE) and nothing about you. Asked for an email to your advisor, the chat drafts one
  for you to copy; Smooth sends nothing to anyone. **Your advisor's answers (since 2026-11-27):** when a plan
  depends on something only an advisor can decide (one course counted for
  two requirements, a placement exam, a heavier semester), the app lists the
  questions to ask them and lets you record each answer as yes or no. The
  questions and your answers are kept on this phone with your plan
  (backed up with it, deleted when you disconnect Canvas). Each planning
  message you send afterwards carries the answers you recorded, so the plan
  can use them; like the rest of that message they are stored by nobody. **Sandbox (since 2026-12-12):** a plan you save to the sandbox (the schedule the chat proposed for a program you have not declared, kept without locking it in) is kept on this phone in its own file, with the audits it was drawn from, until you delete it or disconnect Canvas. Saved plans are not sent anywhere.
- **Searching programs:** the search in "what if" runs on this phone, over
  Penn's public list of programs. On an iPhone with Apple Intelligence,
  when a search finds almost nothing, Apple's on-device model is asked for
  related subject names, which are then looked up in that same list. The
  model runs on the phone; what you type there is sent to no one.
- **It is Penn's reading, shown Smooth's way.** Smooth does not decide what
  counts; Penn's audit does. Substitutions and advisor exceptions appear only
  as the audit reports them, and the screen always links to Path@Penn.
- **Your plan:** the "plan" tab is a table of semesters you fill in yourself,
  by typing a course code or picking from the options your audit still lists
  as open. It is kept in its own file on this phone. Smooth sends it nowhere
  on its own: not to Penn, a paired laptop or "the tree", and to our server
  only inside a "plan with ai" message (above). Because you wrote
  it and Penn cannot give it back, it is included in this phone's ordinary
  backup if you back the phone up (the audit itself is not).
- **Penn Course Review (since 2026-11-28, Penn installs only):** in degree
  mode the app can show Penn Course Review's course-level ratings under the
  courses in your plan: quality, difficulty, workload and how often a section
  was open. To get them, the app signs in to Penn Course Review (Penn Labs'
  site, penncoursereview.com) on this phone with your saved PennKey, the same
  way it signs in to Canvas and Path@Penn, and reads those numbers for the
  courses on your road. It then uploads them to Smooth's server, which keeps
  them per course, with no student id, and shows them to other Penn students
  using Smooth. To ask which ratings Smooth already holds, the app sends
  Smooth's server the course codes it needs ratings for (from your record and
  your plan), only those it has no recent saved ratings for, under the
  anonymous account; the server does not store them with you. Nothing else
  about you goes with them: not your name, your PennKey, your grades or which
  semester you take a course. The server counts how many uploads an account
  makes in a day, to stop abuse, and never which courses. The app never reads
  or keeps instructor-level ratings or written comments. A sign-in that
  happens on its own (when you open the degree screen, a semester or the "add
  course" list) only happens while Duo remembers this phone, so it cannot send
  you a Duo push you did not ask for; when it cannot sign in, a small line
  offers "load penn course review ratings", and tapping it is your own request
  and may sign in the way you would. Nothing is read or shown in the preview
  or the demo. The numbers are kept in a file on this phone and deleted when
  you disconnect Canvas.
- **How to remove it:** disconnect Canvas. That deletes the audit file, your
  plan, your what-if choices and the saved course ratings from this phone and
  closes Penn's page.

## What is sent to our server (and why)

LHF now runs a small backend of our own (Supabase: a Postgres database plus a
few serverless functions) so that two things work better than they could
on-device alone:

- **Course materials, pooled per class.** After you connect Canvas, the app
  fetches your class's syllabus, course pages, module listings, assignment
  descriptions, the PDFs an instructor linked from an assignment's description
  (PDFs only, up to 10 MB each), and announcements using your own logged-in
  session, and uploads the extracted text to our server, keyed by
  Canvas's own course id. Those attached files are the instructor's documents,
  pooled per course like the rest; files you upload yourself and your
  submissions are never read. Every student in the same Canvas course site shares
  one copy: if a classmate already synced it, you get it instantly instead of
  waiting on your own fetch, and a new student gets the whole course's material
  on day one. We record which Canvas section you're in for possible future use,
  but material isn't split by section yet — see "Anonymous accounts" below for
  the limits of this design. This sync is automatic: it runs once after you
  connect Canvas, then again on the app's normal hourly refresh if a course's
  material is stale. There's no manual sync button and nothing to type in.

  **Ed Discussion, for classes that use it (Penn, since 2026-10-02).** If a
  class's Canvas site has an "Ed Discussion" tool, the app opens it the way
  you would, signed in through your own Canvas session, and reads the
  class's Ed board. It keeps only the posts that are course material:
  announcements, pinned posts, and posts written by the instructor or TAs.
  Student posts and questions, private posts, and anonymous posts never
  leave your phone, and no author's name is ever recorded. The kept posts
  are pooled per class exactly like a syllabus. You never type an Ed password or
  token; the Ed session the app receives is stored in this
  phone's Keychain like your Canvas session and deleted with it. (The
  "AI assist" switch below also covers these posts.)

  **Changes found in that material.** Once a course's announcements, Ed
  posts, pages, modules or syllabus are pooled, our server reads each one
  once with an AI model (OpenRouter, the same route as the questions below)
  and writes down the course-level changes it states: a cancelled
  assignment, a new due date, a new task, each with the sentence it came
  from. These notes belong to the class, not to anyone in it: they are shared
  by classmates, say nothing about you, and are removed along with the course
  material they were derived from.
  The "AI assist" switch governs what this phone asks the model about its own
  posts; it does not govern these notes. They are made from the copy of the
  course material a classmate pooled, so a model reads those pooled course
  posts to extract them even if you turned "AI assist" off.
  Disconnecting Canvas removes your enrollment, so nothing further is pooled
  from your phone.

  **What is never included in that upload:** your grades, completions,
  submission state, your work list, your name, or anything else specific to
  you. Only the shared, public-to-the-class content described above. The only
  other request the app makes on its own is the anonymous update-policy check
  described below.

- **Questions you ask "the tree."** When you ask a question, the app sends the
  question, a summary of your classes and work that the app builds on your
  phone, the most relevant excerpts of the pooled course material, the Canvas
  ids of your classes, and the time of the question and your phone's time zone
  (so that due times and "tomorrow" read correctly) to our server, which
  forwards them to an AI model to generate an answer streamed back to you.
  Since 2026-11-02 the app also sends the earlier questions and answers of
  the conversation you are in (the last few exchanges, and only until you
  leave the screen) so a follow-up can refer to them. Neither the question
  nor the answer, and none of the earlier turns, is stored anywhere — see
  "What we keep and for how long" below.

  What the summary holds: for each class, its code, any name you gave it, and
  the grading weights (percentages) from its syllabus or Grade Watcher; and,
  for each item of work from Canvas and Gradescope, each reading, and each
  task the app found in an announcement, its class, its title, the due date
  Canvas or Gradescope gave, where it came from, and **whether it is done**
  (you checked it off or it was turned in), still outstanding, has nothing
  to submit, or was cancelled. So your completion state is sent: one word per
  item, beside the item. If a course post (an announcement or an Ed post) says an item was moved to a
  new date, that new date is sent beside the item too. The summary does not hold your name, any grade or score, a due date
  you changed, a task you added yourself, or your reminder settings.

  The Announcement Watcher's "AI assist" toggle is on by default (you can turn
  it off under Menu → reminders → notifications). With it on, extracting a task and due date from an
  announcement's text works the same way — the announcement
  text goes to the same server and model, and the server doesn't store the
  result either.
  Each of these requests carries the post's title and body, the post's id (a
  Canvas announcement's id, or the Ed thread's), the class code and the post's
  date, and nothing else about you.
  Since 2026-10-18 the same switch covers Ed Discussion announcements and
  pinned posts for classes that use it (Penn): such a post's title and body
  (never an author's name, which the app does not keep) go to the same server
  and model, with the class code, the post's id and the date, once, only when
  an on-device check says the text could contain a task, and only for a class
  you have not hidden. It is text the app already pools per class (see
  above). Since 2026-10-23 an instructor's or TA's ordinary Ed post is sent
  the same way, once, a few a day at most, so the model can say whether it
  still matters; no task is ever made from such a post. The answer to every
  one of these requests also says what kind of post it is and until when it
  matters; the phone keeps that short note (and the tasks, as above), and
  the server keeps nothing. A post read before the server could give that
  note is sent once more, only for the note, a few a day at most and only
  while it is under two weeks old; the second answer's tasks are thrown
  away. With the switch off, Canvas and Ed posts are read on the phone and
  nothing is sent.

  Grade Watcher can also ask the server how a class's Canvas assignment
  groups line up with its syllabus categories. That request carries the
  *names* of the groups and assignments, their points possible and
  submission types — never a score, never whether you submitted anything.
  The answer is a suggestion the report shows you; nothing changes until
  you tap "use it." Because the structure of a class's assignment groups is
  the same for everyone in it, the answer is cached per class and shared
  with classmates, so the model is asked about each class once, not once
  per student.

- **A wake-up call for the Sweeper (Penn, follows your reminder settings;
  since 3.5.0).** The Smooth Sweeper is an alarm your iPhone rings even when
  Smooth is closed, so Smooth has to cancel it beforehand once your work is
  in. To give it a chance to check close to the deadline while it is closed,
  your phone sends our server two things: the device token Apple issues this
  install for push notifications (it identifies the install to Apple, not
  you to us), and a short list of minutes at which the phone would like to
  be woken, at most twenty-four over two days. At those minutes our server
  sends your phone a push that says nothing about your work, only "checking
  your next deadline". A small part of Smooth that runs on your phone even
  after you swipe the app away then asks Canvas, with your own login,
  whether the work is in, cancels the alarm only if it is, and changes that
  line to say so ("PS7 is in · alarm off"). The line makes no sound and
  doesn't light the screen, and Smooth clears these lines the next time you
  open it. For that check, Smooth keeps a second copy of your Canvas session
  cookies in this phone's Keychain that only Smooth's own parts can read:
  this device only, never synced, and deleted when you disconnect Canvas.
  The server never learns which class, which assignment, when it is due or
  whether you submitted: the minutes are just minutes, and we do not log
  them. If the check can't finish (no signal, an expired login, Canvas too
  slow), the alarm rings as usual. Pushes can arrive late or not at all, and
  not at all if you turn off Smooth's notifications, so they help the
  alarm; they never control it.

- **An anonymous account id.** The first time you launch the app, it creates an
  anonymous account with our backend — no email, no password, no name — so the
  server can tell your enrollment and quota apart from every other student's
  without knowing who you are. See "Anonymous accounts" below.

**Offline, or if you've asked more questions than the daily limit, or if our
server is unreachable, ask still works** — it answers from what's already
synced to your phone, exactly as it did before this backend existed, just
without the AI model's help on questions that need it.

## Keeping the app up to date

On launch, and whenever you bring LHF back to the foreground, the app makes a
plain request to a small public file the developer hosts (for example on
GitHub), to check whether your copy of the app is still supported. That
request has no query parameters, no headers identifying you or your device,
and carries nothing about your Canvas or Gradescope data, your grades, or
your coursework — it is a version check, not a phone-home. Like any request
to any website, whoever's server answers it can see an IP address, the way it
could for any page you load, but nothing else about you or your coursework.
If the check finds your build is too old, LHF can show a full-screen notice
that stops the app from opening again until you update; if a newer version
simply exists, it shows a dismissible banner instead. If the check fails for
any reason — no signal, the file is unreachable, anything — the app opens
normally and relies on the last successful check, kept for up to 30 days, in
the meantime. While that notice is up, the app also clears the reminders it
had scheduled and the Home Screen widget shows "update smooth" instead of your
work; both come back once you update.

Requests the app makes to its own backend (the Penn features above) also
carry the app's version number, for example "3.3.0", so the backend can refuse
a version that is no longer supported. The version number is the same for
every copy of that release and says nothing about you.

## Feedback form

Smooth may show a card on the dashboard asking how the app is going, and
Menu → settings has a "send feedback" row. Either one opens a Google Form in
Safari. The app adds nothing to the link and sends the form nothing about
you, your device or your coursework; whatever you type is sent to Google by
the form itself, under Google's privacy policy, and is read by the
developer. The card's wording and link come from the same public update
file described above, so checking for it sends nothing new.

## The Chrome extension (optional, Penn)

Smooth has a Chrome extension for your laptop. It is optional and does
nothing until you pair it with your phone.

- **It uses the Canvas, Gradescope and Ed Discussion sessions already open in
  your browser.** It never reads, copies or stores a cookie or a password;
  Chrome attaches your own session to its requests, the same way it does
  when you open those sites. Your Canvas calendar feed address is looked up
  fresh each time and never saved. Your Ed session token is kept only in
  Chrome's memory and is gone when Chrome closes.
- **It collects course material your phone can't reach**: every course
  announcement, every course page, and the text of PDFs in a course's
  Files or linked from its pages, assignments and modules (slides,
  readings), plus Ed announcements, pinned posts and staff posts under the same
  rule as the phone (never a student's post, never an author's name). That
  material is pooled per class exactly like the phone's ("What is sent to
  our server"), so classmates share one copy.
- **Pairing.** The extension shows a QR code; you scan it with your iPhone and
  confirm "pair this laptop?" in Smooth. The code contains the secret key
  itself, made on the laptop, so anyone who can see or photograph the code
  while it is on screen could read the key: pair in private. The key goes from
  the laptop's screen to your phone's camera and is never sent to our server.
  The code works once, expires after ten minutes, and links nothing unless
  your own phone confirms; an unused code leaves nothing saved on the laptop.
  The server only learns that the extension's anonymous account now belongs
  with your phone's.
- **End-to-end encrypted sync.** With that key, your phone and laptop share
  what you've checked off, due dates you've changed, tasks you've added, and
  your list of what's due. Each device encrypts its copy (AES-256-GCM) before
  it leaves, and our server stores only that encrypted copy. We cannot read
  it, and neither can Supabase. Your name, reminder settings and grades are
  never part of it.
- **What the laptop keeps.** In the extension's storage in Chrome, on your
  laptop: the secret key, the extension's anonymous sign-in, its own copy of
  your checked-off items, due-date edits, tasks and list of what's due, and,
  after each sync, your phone's list of what's due. Chrome stores that the way
  it stores any extension's data; the extension adds no encryption of its own
  on the laptop, so protect the laptop (a screen lock and disk encryption) as
  you would for any saved login.
- **Unpairing** (from the extension, or Menu → classes → accounts → laptop on the
  phone) deletes the extension's account and its encrypted copy from our
  server, and removes the key and your phone's list from the laptop. The
  extension keeps its own copy of your checked-off items, due-date edits and
  tasks there until you remove the extension or clear its data. Disconnecting
  Canvas on the phone does the same on the server side for every paired
  laptop, along with everything listed under "Deleting your data".

## Connecting an AI assistant (optional, Penn, off by default)

- **Not in this build.** The feature below is switched off in the app since
  2026-11-17 and has no screen or switch in it; nothing here happens until a
  later release turns it back on. The one network call it keeps: a phone that
  had this turned on in an earlier build asks the server once to delete its
  work list and disconnect every assistant, then never again. The section stays so the
  promise is on record for that release.

- **What it is.** From Menu → settings → connected agent, you can let an
  AI assistant you already use read your classes through Smooth, and propose
  drafts: Claude at claude.ai or in the Claude apps, or ChatGPT where its
  plan allows custom connectors. Nothing happens until you turn it on and
  approve each connection on this phone.
- **How a connection is approved.** The assistant's sign-in page shows a
  short code and a two-digit number. You open Smooth (a button, or typing the
  code) and pick the matching number. Nothing is approved from the
  assistant's side alone. Each connection shows under Menu → settings with when it
  was last used, and you can revoke it there; revoking stops the assistant at
  once.
- **What the assistant can read.**
  - For each item of work: an id, the class code, the title, the kind, the
    due date (with your own edits applied), whether it is done, whether there
    is anything to submit, the Canvas assignment and course ids, the
    assignment's own Canvas page address (no token), and where it came
    from.
  - The list of your classes: code, name and Canvas course id.
  - Your own tasks: title, class, due date and whether it repeats weekly.
  - The course material already pooled per class (syllabus, pages,
    announcements, Ed posts, and the facts derived from them), which is the
    material described under "What is sent to our server", through the same
    enrollment rule.
- **What it can never read or do.** Grades or scores; your name; any
  password, cookie or session; anything about other students; Canvas
  directly (our server never talks to Canvas). It cannot submit anything. The
  only thing it can do is propose a draft (text, a link or a file), which
  appears on the assignment's card marked as drafted by that assistant. Only
  you, in Smooth, can review and submit it.
- **Drafts on this phone.** Smooth asks our server for your open drafts
  while the app is open (at most every five minutes, never in the
  background). The drafts themselves are kept in the app's memory; a short
  list of which drafts exist (the draft's id, the assignment, the
  assistant's name, a file's name and size, but not the text, link or file)
  is kept on this phone so the cards show it after a relaunch. Opening a
  card with a draft tells our server you have seen it. A file is fetched
  only when you preview or submit it, through a link that works for two
  minutes, and a preview copy is deleted when you close the draft.
- **Submitting.** When you tap submit and confirm, this phone sends the
  draft to Canvas itself, with your own Canvas session, exactly as Canvas's
  website would; our server is not involved and never sees your session.
  A text draft written in markdown can be submitted as a PDF; that PDF is
  made on this phone and never passes through our server.
  Before anything is sent, the phone writes down that it is about to submit
  this draft, so the same draft can never be submitted twice, even if the
  phone loses its connection or the app is closed mid-way; if Canvas's
  answer never arrives, Smooth tells you to check Canvas instead of trying
  again. That record holds the draft and assignment ids, the time and
  Canvas's submission number, stays on this phone, and is deleted when you
  disconnect Canvas or turn the feature off. Afterwards the phone tells our
  server only the outcome (submitted with Canvas's submission number, or
  failed with a short reason such as "rejected"), never your session or
  the submission's content.
- **What our server keeps for this.** The work list above, in readable form,
  replaced each time the phone uploads it; the connection records (which
  assistant, when it was made, when it was last used); and the drafts the
  assistant proposed, including a file it attached, until you submit or
  decline them. A draft's file is deleted from our storage as soon as you
  submit, decline or fail it, and all drafts are deleted when you turn the
  feature off. This is the one place Smooth keeps a readable copy of your
  work list; everything else in this policy stands.
- **Who receives it.** The AI assistant provider you chose, under that
  provider's own terms (Anthropic:
  https://www.anthropic.com/legal/privacy; OpenAI:
  https://openai.com/policies/privacy-policy), and our own server (Supabase).
  We send nothing to a provider on our own; the assistant pulls what it asks
  for, when you are using it.
- **How to stop it.** Revoke one connection under Menu → settings → connected agent. Turn
  the feature off, which deletes the stored work list and revokes every
  connection. Disconnecting Canvas or deleting the account does the same.
  Deleting the app does not revoke connections on the assistant's side; you
  remove the connector there.
- **Academic integrity.** What you submit is your responsibility under your
  school's rules, and Smooth marks every draft with the assistant's name so
  that is never hidden.
## One anonymous count: which school

Once, after you connect Canvas, the app tells our poster-scan server
(smooth-poster-scans.jazzysmile20.chatgpt.site, the small service described
under "Ambassador mode" below) which school you connected. The message is
two things: the web address of that school's Canvas site (for example
`canvas.upenn.edu`), and whether Smooth was already set up on this phone
before the update that added the count. That is the whole message. It
carries no id, no name, no account, and nothing about your classes or your
work. It is sent one time per install, not each time you open the app, and
preview mode never sends it.

- **What the server keeps:** a tally, one number per school per day. There
  is no row per phone, so we can't tell who is in a count, and there is
  nothing of yours to look up or delete.
- **Your network address:** like any web server, ours sees the address a
  message comes from. It does not store it. To stop one person from
  inflating a school's number, it keeps a scrambled form of the address,
  mixed with a random value that changes every day, for that day only. Both
  are deleted the next time the server is used after the day ends.
- **Why:** we show each school's total to the students who volunteer as
  campus ambassadors there, and we use it to see where Smooth is being
  used.

If your school is not Penn, this (plus ambassador mode, if you sign in to it) is the only thing the app sends us on its own.

## Ambassador mode (optional, for campus ambassadors only)

A few students help spread the word about Smooth at their schools. If one
of them signs in to **Menu → settings → ambassador** with the code a founder texted
them, the app talks to our ambassador server (the same small service that
counts poster scans, at smooth-poster-scans.jazzysmile20.chatgpt.site). It
is separate from the server described above and shares nothing with it.

What it sends, and only while signed in: the code; which anonymous campus
app the ambassador picked and the phone's time-zone offset (so "today's
post" is their today); and what they tap on that page: "done" on a task,
a pause, and the feedback they type. Since 2026-11-11 an
ambassador can also send a **poster idea**: a picture they choose, a note,
or both, and only when they tap "send". The picture is rebuilt from its
pixels on the phone first, at no more than 1280 pixels and 600 KB, so
nothing the camera attached to it (location, device, time) goes with it.
Only the founders can see a poster idea; it is stored with the
ambassador's roster row until a founder deletes it. Since 2026-11-18 an
ambassador can send two more things, each only when they tap "send". **A
look at their school's feed:** they choose a screen recording of an
anonymous campus app, and the phone pulls up to 16 still pictures out of
it, shrinks each to at most 1200 pixels and 200 KB, and sends the stills.
The video itself never leaves the phone. The stills show whatever was on
screen in the recording, other students' anonymous posts included, which is
why the sheet says to check that nothing private is on screen. **How a post
did:** one screenshot they choose (shrunk to at most 300 KB), which app it
was on, what kind of post it was, and the upvote and view counts they type.
Only the founders can see either, and both are stored with the ambassador's
roster row until a founder deletes them. The founders can also write a post
for an ambassador to try; the page shows it. Opening "all posters"
loads that school's poster pictures from the same server. It never sends
anything about classes, Canvas, Gradescope, Ed, or the rest of the app, and
no name or contact detail beyond what the founder already typed into the
ambassador roster. How many posters the ambassador says they have put up, and which
days they posted, stay on the phone and are never sent. The daily reminder is a local notification scheduled on
the phone, not a push from a server. "Sign out" removes the code from the
Keychain, the cached page from the phone, and the reminders. The server
keeps the ambassador's roster row, their link-open counts, their logged
posts, their poster ideas, their feed stills, their post results and
their feedback until the founders remove them. Students who are
not ambassadors never trigger any of this; the row in settings does
nothing until a code is entered.

## Who we send data to

- **Supabase** hosts our database and server functions. They act as our
  infrastructure provider; they don't get a separate copy for their own use
  beyond running the service.
- **OpenRouter**, and the AI model providers it routes to, process the
  questions "the tree" is asked (and, if AI assist is on, announcement and
  Ed post text) in order to generate an answer. We send every request with OpenRouter's
  data-collection-deny setting turned on, which instructs providers on that
  route not to retain or train on the request. We don't control what
  OpenRouter or upstream providers do beyond honoring that setting, but it's
  the strictest option they offer.

- **Google**, only if you connect Google Calendar: your phone sends the exam
  and class events described under "Calendar sync" to your own Google
  account. Apple Calendar events stay in your own calendar account.

Final exam times (Penn). Our server reads each enrolled class's final exam
day, time and rooms from Path@Penn's public course search, the same page
anyone can open without signing in, and keeps them with the class's other
public course information. It asks by course code only; nothing about you,
your account or your section is sent to Penn, and your phone sends nothing
new for it.

We do not sell data, run ads, or share anything with data brokers, and we have
no relationship with Supabase or OpenRouter beyond paying for infrastructure
and API access.

## What we keep and for how long

- **Course materials** are kept as long as they're current, shared per Canvas
  course as described above. They're not tied to you individually — deleting
  your account doesn't delete a course's shared material, because it isn't
  your data; it's the course site's public content.
- **Questions and answers are never stored**, not even briefly for debugging.
  There is no transcript. What we do keep about asking is two kinds of record,
  both tied to your anonymous account id and to nothing else about you:
  - a per-day count of how many questions were asked and a running token
    total, used to enforce fair-use limits; and
  - one log row for each request: when it was made, which model answered, how
    it ended (answered, empty, error, over the daily limit), how many tokens
    went in and came out, how many characters and pieces of the answer
    streamed back, how long each stage took, and, if it failed, a short error
    note (at most 200 characters). No column in that table can hold the
    question, the summary, the excerpts or the answer. We read these rows to
    see whether answers are quick and working; the app never reads them back;
    they have no automatic expiry today; and they are deleted with your
    anonymous account when you disconnect Canvas.
- **Your enrollment list** (which Canvas courses you're synced to) is kept so
  the pooling and quota system work, and is deleted if you delete your
  account. It includes your section number for each class, so ask can tell
  when and where your own section meets: read from the class's name on
  Canvas, or, when the name has none, from the sections Canvas lists for
  your own enrollment. The section's name stays on your phone; only the
  number is sent.
- **Encrypted sync copies**, if you paired the Chrome extension: one
  encrypted copy per device, replaced each time that device syncs, deleted
  when you unpair or disconnect Canvas. We hold no key to them.
- **Agent connection records, your work list and drafts**, only if you turned
  on "connected agent": the readable work list (replaced on each upload),
  one record per connected assistant, and the drafts it proposed. They are
  deleted when you revoke the connection (its record), turn the feature off,
  disconnect Canvas or delete your account (all of them), and a draft is
  deleted when you submit or decline it.
- **Your wake-up schedule**, if reminders and the Sweeper are on: one row per
  install holding the push token and the next minutes to wake you, replaced
  on every refresh, deleted when you turn reminders off, disconnect Canvas or
  delete your account, and deleted by us when Apple says the token is no
  longer valid.

## Deleting your data

**Disconnecting Canvas** (Menu → classes → accounts → canvas) deletes your class data
from our server along with your login on the device: your enrollment records,
your usage counters, your per-request log rows (see "What we keep"), and the
anonymous account itself, and it removes the Canvas calendar feed address, the
saved PennKey password and the Ed Discussion session from this phone, and it
unpairs every laptop: their anonymous accounts and encrypted sync copies are
deleted too. It also revokes every connected AI assistant and deletes the
stored work list and the drafts, and deletes your Sweeper wake-up schedule
(the push token and the minutes). The confirmation says so before you tap it. If our server can't be reached at that moment, your login still comes off
the phone right away, and the app keeps retrying the server-side deletion
on later launches until it succeeds (Menu → classes shows "couldn't reach smooth
· will retry" meanwhile). If the server refuses the deletion outright, the
app stops retrying and says so. It does not delete the shared course
material other students are still using, because that material was never
yours alone — it's the same syllabus and assignment pages every enrolled
student can already see on Canvas. Disconnecting Gradescope removes your
Gradescope login and its synced work from this phone.

**Deleting the app does not remove everything.** iOS removes the app's own
storage with it: your list of work and what you've checked off, your grade
readings and settings, the announcements list and the widget snapshot. iOS
does not remove Keychain items when an app is deleted. If you delete Smooth
and install it again on the same phone, these can still be there: your Canvas
and Gradescope session cookies (including the Sweeper's copy of the Canvas
ones), your Canvas calendar feed address, a PennKey
password you saved, your Ed Discussion session, the key that signs the phone
in to its anonymous account, and a laptop pairing key. Smooth does not clear
them when it is installed fresh, so a reinstall is not a clean sign-out. They
are kept on this phone only (never in iCloud or on another device), and a
saved PennKey password only ever goes to Penn's own login page, as described
above. To remove them, disconnect Canvas and Gradescope under Menu → classes before you
delete the app. Deleting the app also does not delete anything on our server
(only disconnecting Canvas does that) or the copy in your iCloud if you turned
sync on (you remove that in iOS Settings, as described under "iCloud sync").

## Anonymous accounts

Signing in anonymously means there's no email, password, or name tied to your
account — just an id the server uses to tell requests apart for enrollment and
quota purposes. One honest limitation: the app currently tells the server
which Canvas courses you're in, and the server takes that at face value rather
than verifying it against Canvas directly (verifying it would require the
server to hold your Canvas login, which we've deliberately built the whole
system to avoid). In practice this means a tampered copy of the app could
claim membership in a course it isn't enrolled in and read that course's
pooled material — material that's already visible to every real student in
that course's Canvas site, so nothing personal is exposed this way, but it's
worth stating plainly rather than implying a guarantee we haven't built.

## What we don't do

- **No tracking or advertising**, and no data broker or ad network ever
  receives anything from this app. The only usage number we collect is the
  one anonymous count per install described under "One anonymous count:
  which school"; nothing follows you across launches, screens or apps.
- **No third-party SDKs.** The app is built directly against Apple's and
  Supabase's plain HTTP APIs — no analytics kit, ad kit, or crash reporter
  bundled in.
- **No push notifications with anything in them.** Reminders are scheduled
  and delivered locally on your device. The only push is the Sweeper's
  check-in above, which carries no information about your work.
- We don't sell your data. There's nothing to sell: we keep no questions,
  answers or grades, and no readable list of your work unless you turn on
  "connect an AI assistant", which keeps exactly that list for you and
  deletes it when you turn it off.

## Affiliation

LHF is an independent app. It is not affiliated with, endorsed by, or
sponsored by the University of Pennsylvania, Instructure (Canvas), Turnitin
(Gradescope), Supabase, or OpenRouter.

## Children's privacy

The app is intended for university students and is not directed at children
under 13.

## Changes

If this policy changes, the updated version will be posted at this page.

## Contact

Questions about this policy: **lowhangingfruit.help@gmail.com**

## Finding your school

School search runs on your device against a bundled list of 220 university
Canvas sites. Search terms are not sent to Instructure or saved as search
history. You can enter your Canvas address if your school is missing.
Selecting a result opens that school's sign-in page.
