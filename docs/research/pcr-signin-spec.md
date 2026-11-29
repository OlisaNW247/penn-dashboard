# Penn Course Review: sign-in and course-level read, from source (2026-11-28)

Read from source only. No request was sent to any Penn or Penn Labs host. Everything marked **[live]** is unproven until a phone does it (section 6).

Sources and citation prefixes (clones in the session scratchpad):

- `PC:` pennlabs/penn-courses `backend/` at commit 4111d6f. `PCF:` its `frontend/review/`.
- `DLA:` pennlabs/django-labs-accounts at 1eec4fc.
- `PLAT:` pennlabs/platform `backend/` at 51cbbec.
- `DOT:` django-oauth-toolkit 3.4.1 (the wheel pip resolves today; Platform pins its own version, so line numbers may differ a little).
- `Smooth:` this repo.

The repos describe how Penn Labs' code behaves. The deployed values (client id, redirect URI, which Application rows exist in Platform's database) are not in any repo and are called out where they matter.

## 1. Login flow

### 1.1 Shape

penncoursereview.com is a Django app (`PC`) with a React SPA served from the same host (`PCF utils/api.js:1`, `API_DOMAIN` = `window.location.host`; routes at `k8s/main.ts:119` map `penncoursereview.com` `/` to the frontend and `/api` to the backend). It has **no password login of its own**. It logs in through Penn Labs' Platform using OAuth2 authorization-code, and Platform logs in through Penn's Shibboleth IdP.

- `PC settings/base.py:127-130`: `AUTHENTICATION_BACKENDS = ["accounts.backends.LabsUserBackend", ModelBackend]` (that `accounts` is django-labs-accounts).
- `PC urls.py:41-42`: `/accounts/me/` is PC's own view; everything else under `/accounts/` is `DLA accounts.urls` (`DLA accounts/urls.py:9-14`: `callback/`, `login/`, `logout/`, `token/`).
- `DLA accounts/settings.py:6-14`: defaults `PLATFORM_URL = https://platform.pennlabs.org`, `SCOPE = ["read","introspection"]`; `CLIENT_ID`, `CLIENT_SECRET`, `REDIRECT_URI` come from env `LABS_CLIENT_ID`, `LABS_CLIENT_SECRET`, `LABS_REDIRECT_URI`.
- `PC settings/production.py:23` replaces the whole `PLATFORM_ACCOUNTS` dict with `{"ADMIN_PERMISSION": ...}`, so in production the base dev values (`PC settings/base.py:156-162`, `platform-dev.pennlabs.org`, `clientid`) are gone. Production uses the `DLA` defaults plus the three `LABS_*` env vars. Nothing in the repos says what they are.
- If `LABS_REDIRECT_URI` is unset, the redirect URI is the request's own `.../accounts/callback/` (`DLA accounts/views.py:31-37`), i.e. `https://penncoursereview.com/accounts/callback/`.

### 1.2 Start URL

`GET https://penncoursereview.com/accounts/login/?next=/`

The SPA does exactly this when `/accounts/me/` says signed out: `PCF utils/api.js:31-35` (`redirectForAuth`, `next` = path+query). `next` must start with `/` or it is replaced with `/` (`DLA accounts/views.py:46-49`).

Hop 0 of the view, `DLA accounts/views.py:45-63`:

- stores `next` and an OAuth `state` in the Django session (so the session cookie must be accepted on this very response);
- if `request.user.is_authenticated`, it **skips everything** and redirects to `next` (line 51, 63). So starting the flow while already signed in is cheap and harmless.

### 1.3 Redirect chain (signed out everywhere)

| # | Host | URL / action | Source |
|---|------|--------------|--------|
| 1 | `penncoursereview.com` | `/accounts/login/?next=/` answers 302 | `DLA views.py:57-62` |
| 2 | `platform.pennlabs.org` | `/accounts/authorize/?response_type=code&client_id=...&redirect_uri=https://penncoursereview.com/accounts/callback/&scope=read+introspection&state=...` | `DLA views.py:52-59`, `settings.py:8,10` |
| 3 | `platform.pennlabs.org` | The authorize view is `LoginRequiredMixin`, so a signed-out user is redirected to Django's `LOGIN_URL`, which Platform does not set, so the default `/accounts/login/?next=<the authorize URL>` | `DOT views/base.py:7,38`; `PLAT Platform/settings/base.py` has no `LOGIN_URL` (grep) |
| 4 | `platform.pennlabs.org` | `/accounts/login` is the one path nginx wraps in Shibboleth (`shib_request /shibauthorizer`). The Shibboleth SP starts SAML2 SSO | `PLAT docker/nginx-default.conf:27-37`; `docker/shibboleth/shibboleth2.xml:42-44` |
| 5 | `idp.pennkey.upenn.edu` | SAML request to `https://idp.pennkey.upenn.edu/idp/profile/SAML2/Redirect/SSO` (IdP entityID `https://idp.pennkey.upenn.edu/idp/shibboleth`) | `PLAT docker/shibboleth/metadata.xml:1,44-47` |
| 6 | Penn login | PennKey form (see 1.4), then Duo if the browser has no Duo trust | not in these repos |
| 7 | `platform.pennlabs.org` | IdP POSTs the SAML response to `/Shibboleth.sso/SAML2/POST` (nginx `location /Shibboleth.sso`), SP sets its `_shibsession_*` cookie, redirects back to `/accounts/login/?next=...` | `PLAT nginx-default.conf:16-20`, `shibboleth2.xml:34` |
| 8 | `platform.pennlabs.org` | `LoginView.get` reads the Shibboleth headers (`HTTP_EMPLOYEENUMBER`, `HTTP_EPPN`, ...), `auth.login`, Django `sessionid` for platform.pennlabs.org, redirect to `next` (the authorize URL) | `PLAT accounts/views.py:83-109` |
| 9 | `platform.pennlabs.org` | `/accounts/authorize/...` now runs. **Consent page or immediate redirect**, see 1.6 | `DOT views/base.py:252-285` |
| 10 | `penncoursereview.com` | 302 to `/accounts/callback/?code=...&state=...` | OAuth |
| 11 | `penncoursereview.com` | `CallbackView`: pops `state` and `next` from the session, **server-side** POSTs the code to Platform `/accounts/token/`, POSTs `/accounts/introspect/`, `auth.authenticate` + `auth.login(request, user)` (sets PC `sessionid`), 302 to `next` | `DLA views.py:66-104` |

Everything is top-level navigation (302s and one form POST). The only script the SPA needs is its own; **no popup and no `window.opener` is involved**, unlike Path@Penn (`Smooth: PathPortal.swift:647-668`). A hidden WKWebView only needs normal main-frame navigation.

If Platform already has a live session for this web view (cookie jar remembers it), steps 3-8 collapse: 2 goes straight to 9. If Platform and the IdP both remember the browser, the PennKey form never appears.

### 1.4 Which form the automation fills

Step 6 is Penn's IdP, `idp.pennkey.upenn.edu` (SAML SSO location above). `Smooth: PennKeyLoginForm.swift:42-48` lists `weblogin.pennkey.upenn.edu` and `idp.pennkey.upenn.edu` as the same login host family and fills that form. The Platform repo names only `idp.pennkey.upenn.edu` (`metadata.xml:44-47`); whether the first page is served on `weblogin.` or `idp.` is not in source. **[live]** Either way it is the same Penn form the Canvas and Path@Penn paths already fill, with the same SAML-through-IdP shape as Canvas.

Duo: the IdP gates Duo, not Platform. Duo's remembered-device trust set by the Canvas login data store carries over if the PCR web view uses that same data store, exactly as `PathPortal` does (`Smooth: PathPortal.swift:859`, `LoginDataStores.canvas`).

### 1.5 End state meaning "signed in", and detecting "signed out"

Authoritative probe, the one the SPA itself uses: `GET https://penncoursereview.com/accounts/me/` (`PCF utils/api.js:47-54`: any 2xx is signed in, anything else signed out).

- Signed in: 200 with JSON `{username, first_name, last_name, profile, is_staff}` (`PC courses/views.py:485-497`, `courses/serializers.py:444-469`, view requires `IsAuthenticated`). **This body is the student's PennKey, name and profile: read only the status code, never log or upload the body.**
- Signed out: **403** (not 401). DRF puts `SessionAuthentication` first (`PC settings/base.py:198-202`), which has no `WWW-Authenticate` header, so DRF answers 403. Confirmed by the repo's own tests: `PC tests/review/test_api.py:928-948` (`NoAuthTestCase`, 403 on every review route). The same 403 comes from `/api/review/course/...` when the session is missing.
- Cookie evidence (secondary): PC `sessionid` on `penncoursereview.com`. Settings do not override anything (grep of `PC settings/*.py` for `SESSION`/`COOKIE`/`CSRF`/`CORS`: only `CSRF_TRUSTED_ORIGINS` in development), so Django defaults apply: cookie name `sessionid`, host-only (no `Domain`), `HttpOnly`, `SameSite=Lax`, not marked Secure, 14-day `Max-Age` from login (`SESSION_COOKIE_AGE` = 1,209,600 s, not refreshed unless `SESSION_SAVE_EVERY_REQUEST`, which is unset). **[live]** confirm the actual Set-Cookie attributes.
- "Flow finished" navigation signal: the main frame lands on a `penncoursereview.com` URL that is not `/accounts/callback/` (the SPA at `next`), after having visited `platform.pennlabs.org`. Then confirm with the `/accounts/me/` status.
- Failed flow signals: a 500 on `/accounts/callback/` (e.g. `request.session.pop("state")` raising `KeyError` if the session cookie was lost, `DLA views.py:77`; or `HttpResponseServerError` at line 104 when Platform rejects the token); the page left on `platform.pennlabs.org/accounts/authorize/...` showing a consent form (1.6); the page left on the IdP with a form error.

### 1.6 Consent / authorize click

Not answerable from the repos alone. Facts:

- Platform's `/accounts/authorize/` is stock `oauth2_provider.AuthorizationView` (`PLAT accounts/urls.py:48`). Stock behaviour: render a consent form ("Authorize <app>?") **unless** the Application row has `skip_authorization = True` (`DOT views/base.py:268-272`, field `models.py:234`, default False) or `approval_prompt=auto` is passed and a valid token with the scopes already exists (`DOT base.py:257,274-`). Default `REQUEST_APPROVAL_PROMPT` is `"force"` (`DOT settings.py:82`).
- django-labs-accounts passes no `approval_prompt` (`DLA views.py:52-59`).
- Platform has no template overrides for it (grep: no `authorize` html in `PLAT`), and `skip_authorization` appears nowhere in `PLAT` code. It would be set in the production database.
- So: the PCR Application row presumably has `skip_authorization = True` (otherwise every Penn student would see a consent page at every login, and the SPA reload loop in `AuthPage.js:14-31` would be awkward). **[live]** If it does not, the automation must detect `platform.pennlabs.org/accounts/authorize` with a form and either tap its "Authorize" button (stock DOT template: form `#authorizationForm`, submit `name="allow"`) or hand the web view to the student.

### 1.7 Session length

- PC `sessionid`: 14 days from the callback (Django defaults, 1.5). When it lapses, the next `/accounts/me/` is 403 and the flow restarts; if Platform's own session and the IdP/Duo trust are still alive the restart needs no password.
- Platform `sessionid` on `platform.pennlabs.org`: no `SESSION_*` overrides in `PLAT Platform/settings/*.py` (grep), so Django's 14 days.
- Shibboleth SP session on Platform: `lifetime="28800"` (8 h), `timeout="3600"` (`PLAT shibboleth2.xml:34`). It only matters for `/accounts/login` on Platform; after step 8 Platform's Django session carries the user, so the SP session expiring does not log them out of Platform until they hit `/accounts/login` again (which only happens when the Django session is gone).
- OAuth: authorization code lives 60 s, access token 36,000 s, refresh token no expiry (`DOT settings.py:62-65`). **Irrelevant to API calls on penncoursereview.com**: the tokens are stored server-side (`DLA models`, `views.py:101-104`/`backends.py` token update) and PC authenticates the browser by its Django session, not by the token. The Bearer path (`PC settings/base.py:198-202`, `DLA authentication.py`) exists for mobile apps and is not needed.
- Penn's IdP/Duo trust is the long pole (about 30 days for Duo trust per Smooth's own notes in `CLAUDE.md`, "Stay signed in").

### 1.8 CSRF and CORS for the reads

- The course-level endpoints are `GET`. `CsrfViewMiddleware` (`PC settings/base.py:64`) does not enforce on safe methods, and DRF's `SessionAuthentication` only checks CSRF in effect for unsafe methods. So **GET with the `sessionid` cookie and no CSRF token works**, as the SPA does (`PCF utils/api.js:23-29`: plain `fetch(url)`, no headers, no `credentials` option, same-origin default sends cookies).
- CORS: `corsheaders` middleware is present (`PC base.py:46,60`) but **no `CORS_*` setting exists in `PC`** (grep). Platform allows all origins (`PLAT base.py:190`), PCR does not. So fetch **same-origin from a page whose origin is `https://penncoursereview.com`** (run the script inside the web view after loading any PCR URL), or use native `URLSession` with copied cookies. A fetch issued from some other origin would be blocked by CORS even with the cookie.

## 2. Course-level endpoints

Base: `https://penncoursereview.com/api/review/` (`PC urls.py:13` and `review/urls.py`).

### 2.1 `GET /api/review/course/{course_code}` (course reviews)

Route `PC review/urls.py:19-23` (`<slug:course_code>`, no `cache_page`). View `PC review/views.py:135-161` (`@permission_classes([IsAuthenticated])` at line 135). Optional query `semester=YYYYx` picks which course's topic (`views.py:137,164-184`). The SPA also sends `?token=platform` (`PCF api.js:2,76`); **no code in `PC review/views.py` reads `token`**, so it is ignored. Server-side caching: Django cache key per course code and per topic, plus the `CachedReviewResponse` table filled by `precompute_pcr_views` (`views.py:139-159`; `management/commands/precompute_pcr_views.py`). The body is therefore the output of `manual_course_reviews` (`views.py:187-309`) in both paths.

Response (build: `views.py:296-309`; field docs: `review/documentation.py:132-252`):

```
{
  "code":                       "CIS-1200",            // most recent primary code of the topic (views.py:203, docs :137-140)
  "last_offered_sem_if_superceded": null | "2019C",    // :206-218 (spelling "superceded" is the real key)
  "name":                       "Programming Languages and Techniques I",  // course title (:299 via course["title"])
  "description":                "...",
  "aliases":                    ["ESE-1200", ...],     // crosslistings of the most recent course (:204)
  "historical_codes": [ { "full_code": "CIS-120", "semester": "2022C", "branched_from": false }, ... ],  // :221-243
  "latest_semester":            "2025C",               // see below
  "num_sections":               int,                   // sections across all semesters (util.get_num_sections, :276-279)
  "num_sections_recent":        int,
  "instructors": { "<instructorId>": { "id", "name", "average_reviews", "recent_reviews", "latest_semester", "num_semesters" }, ... },   // :306
  "registration_metrics":       bool,                  // :307, true if plots exist
  "average_reviews":            { rXxx..., rSemesterCalc, rSemesterCount },   // :308 via get_average_and_recent_dict_single
  "recent_reviews":             { rXxx..., rSemesterCalc, rSemesterCount },
  "num_semesters":              int                    // = average_semester_count (util.py:84)
}
```

`latest_semester` and `num_semesters` come from `get_average_and_recent_dict_single` (`review/util.py:68-90`: `"num_semesters": values_dict["average_semester_count"]`, `"latest_semester": values_dict["average_semester_calc"]`). Note: `latest_semester` is the newest semester of a section in the aggregation filter, not necessarily one with reviews (`annotations.py:189-197`).

`average_reviews` / `recent_reviews` keys, from `review/models.py:71-88` (`REVIEW_BIT_LABEL`) plus extras (`documentation.py:12-24`), each rewritten by `to_r_camel` = `"r"` + title-cased words (`util.py:36-40`, `make_subdict` `:43-55`, which also **drops null values**, so any key can be absent):

- Ratings, scale 0-4: `rInstructorQuality`, `rCourseQuality`, `rCommunicationAbility`, `rStimulateInterest`, `rInstructorAccess`, `rDifficulty`, `rWorkRequired`, `rTaQuality`, `rReadingsValue`, `rAmountLearned`, `rRecommendMajor`, `rRecommendNonmajor`, `rAbilitiesChallenged`, `rClassPace`, `rInstructorEffective`, `rNativeAbility`. (Scale: `ReviewBit.average` doc "ranges from 0 to 4", `models.py:112-118`.)
- Extras (`annotations.py:98-188`, enabled because `extra_metrics=True` at `views.py:268-273`): `rFinalEnrollment` (average final enrollment, from `review__enrollment`), `rPercentOpen` (average share of the add/drop period a section was open, 0-1), `rNumOpenings` (average number of "opened" status updates in add/drop), `rFilledInAdvReg` (share of sections full at the start of advance registration, 0-1; the schema text calls it a "percent", the SQL averages 0/1 values).
- Meta: `rSemesterCalc` (the newest semester in the set), `rSemesterCount` (distinct semesters).

Averages are averages over the sections' review bits, filtered to reviews with `responses > 0` (`annotations.py:90,239`). **No field at course level carries a count of responses/forms.** `rSemesterCount` and the top-level `num_semesters`, `num_sections`, `num_sections_recent` are the only counts. Response counts exist only at section level (`forms_returned`/`forms_produced` in the instructor-for-course route, `documentation.py:552-559`), which is instructor-level and out of scope. `ReviewBit.rating0-4` histograms (`models.py:123-`) are not exposed anywhere.

**Per-semester history:** none at course level. `average_*` aggregates all semesters; `recent_*` is only the single newest semester with reviews. There is no per-semester breakdown endpoint except `/api/review/course/{code}/{instructor_id}` (`review/urls.py:39-43`), which is per-instructor and must not be used.

**Keys to strip for course-level-only upload:** `instructors` (whole object: instructor ids, names, per-instructor ratings). Everything else above is course-level. Also keep out of the upload anything from `/accounts/me/`. Instructor names also never appear elsewhere in this payload (`aliases`, `historical_codes` are course codes), so dropping `instructors` is sufficient.

Dedupe note: `average_reviews` is an unweighted mean of per-section averages (`ReviewBit` rows), not response-weighted, so it will not match any response-weighted number.

### 2.2 `GET /api/review/course_plots/{course_code}` (registration metrics)

Route `PC review/urls.py:24-28`, wrapped in `cache_page(DAY_IN_SECONDS)`. View `PC review/views.py:354-457`. Query params: `semester` (picks the topic like 2.1, `:358-361` and the doc'd param `:322-330`) and `instructor_ids` (comma list; **omit it**, it filters to instructors' sections, `:386-391`). Only call it when `registration_metrics` was true in 2.1.

Response (`views.py:433-457`, docs `documentation.py:254-295`, `plots_schema` `:25-96`):

```
{
  "code": "CIS-1200",    // NOTE: this echoes the code in the URL, not the topic's most recent code (views.py:434, "code": course_code)
  "current_add_drop_period": { "start": ISO-8601 datetime, "end": ISO-8601 datetime },
  "average_plots": {
    "pca_demand_plot_since_semester": "2019C" | null,
    "pca_demand_plot_num_semesters": int,
    "pca_demand_plot": [[percent_through, relative_demand], ...] | null,
    "percent_open_plot_since_semester": "2019C" | null,
    "percent_open_plot_num_semesters": int,
    "percent_open_plot": [[percent_through, percent_open], ...] | null
  },
  "recent_plots": {   // same six keys, for the single most recent semester before the current one
    ...
  }
}
```

- Both plots are arrays of `[x, y]` pairs, x = fraction of the add/drop period elapsed (0-1), y = value in 0-1 (`documentation.py:25-70`). Floats are noisy (0.35000000000000003); round on the phone.
- `pca_demand_plot` = relative Penn Course Alert demand; `percent_open_plot` = share of the topic's sections open over time. A "percent open" scalar and "fill before add/drop" scalar are in 2.1, not here: `rPercentOpen`, `rNumOpenings`, `rFilledInAdvReg`.
- Included sections: sections of semesters strictly before the current one (`views.py:83-86`), no summer (`:68`), capacity > 0 and has status updates (`:69-70`), no special-approval/permit restrictions (`:71-76`), not status "X". So a course may legitimately return `null` plots and `num_semesters` 0 (`views.py:409-429`).
- Known upstream quirk: `recent_plots.percent_open_plot_num_semesters` is computed from `recent_demand_plot`, not the percent-open plot (`views.py:451`). Do not trust that one number; derive it from whether `percent_open_plot` is null.
- `current_add_drop_period` is global-ish (current semester), not course specific; do not store per course.
- Response is cached for a day with `cache_page` (see 4).

### 2.3 Not needed / not to call

`/api/review/instructor/{id}`, `/department/{code}`, `/course/{code}/{instructor_id}` (instructor-level). `/api/review/autocomplete` (`PC review/views.py:767-`) has no `permission_classes`, so it is open (DRF default permissions apply, none are configured in `REST_FRAMEWORK`, `settings/base.py:195-203`); it is a code catalogue (`full_code`, `title`, ...) usable to learn valid codes, and it is **not** a sign-in probe because it answers 200 signed out. **[live]** confirm.

## 3. Course codes

- Format: dash-joined `DEPT-NUMBER`, e.g. `CIS-1200` (`PC courses/models.py:211-216` and `:385`, `full_code = f"{department.code}-{code}"`; docs `documentation.py:139`). Not `CIS 1200`, not `CIS1200`.
- URL converter is `<slug:course_code>` (`review/urls.py:20,25`), Django slug = letters, digits, `-` and `_`. `CIS 1200` or `CIS%201200` **does not match the route**, so Django's own resolver answers 404 (not a DRF JSON body) before authentication even runs.
- The lookup is an exact, case-sensitive match on `full_code` (`views.py:164-184`: `full_code=course_code`). `cis-1200` yields 404.
- Smooth's code → `CIS-1200` conversion: uppercase department letters, single `-`, number with optional trailing letter (3-4 digits, or 3 letters, per the regex `courses/util.py:238-241`). Smooth's own `CourseCode.parse` produces `"CIS 1200"`; replace the space with `-`.
- Renumbering/crosslisting: the lookup matches **any** `Course` row (any semester) with that `full_code` (`course_filters_pcr`, `views.py:89,164-184`), then answers for its `topic`, using `topic.most_recent` (`:198-203`). So an old three-digit code (e.g. `CIS-120`) and a crosslisted code both return the topic's current primary code in `code`, with the others in `aliases` / `historical_codes` (`:204,221-243`). Treat the response's `code` as canonical and store the requested code as an alias. A code that was **branched** into several courses (fall 2022) resolves to one of them; the response flags the other lineage with `branched_from: true` in `historical_codes` (`documentation.py:161-164`).
- 404: unknown code, or a code whose courses all fail `course_filters_pcr` (no title, no description and no reviews), `Http404()` at `views.py:146,156` (DRF returns `{"detail":"Not found."}`). 404 tests: `PC tests/review/test_api.py:903`. Check order: authentication runs first for resolvable routes, so signed-out is 403, signed-in unknown is 404 (`:928-948` vs `:903`).
- `semester` query: a semester for which that code does not exist is also 404 (`most_recent_course_from_code` raises `Course.DoesNotExist` with the combined filter, `:164-184`). Do not send it.
- 403 vs session loss mid-run: treat any 403 as signed out and re-probe `/accounts/me/` once before restarting the flow, so a single course with an odd answer does not trigger a re-login.

## 4. What can break a hidden WKWebView, and caching

- User-agent: nothing in `PC` or `DLA` branches on the user agent (grep; the only UA strings are in outbound scrapers `courses/management/commands/sync_path_status.py:141` and `degree/utils/path_client.py:32`). Platform's own nginx config has no UA rule (`PLAT docker/nginx-default.conf`). The IdP/Duo are the risk; Smooth already uses `LoginUserAgent.mobileSafari` for the same IdP (`Smooth: PathPortal.swift:662,874`). Use the same.
- Popups / `window.opener`: not used anywhere in this flow (1.3), no `window.open` in `PCF` login code (`api.js:31-35` is `window.location.href`). The `createWebViewWith` handling PathPortal needs is not needed here. Do keep the guard that rejects unrelated popups.
- Cookies: three origins set cookies in sequence (`penncoursereview.com`, `platform.pennlabs.org`, `idp.pennkey.upenn.edu`, plus Duo). All hops are first-party top-level navigations, and Django's defaults are `SameSite=Lax`, which is sent on top-level GET navigations, so the callback's session lookup works. `state` is stored in the session at hop 1 and needs the PC `sessionid` set on the first response (`views.py:50,61`), so the web view's cookie store must be persistent for the whole chain. A data store that blocks third-party cookies is not an issue (nothing is cross-site embedded).
- Same-origin fetch: run the read as `fetch("/api/review/course/CIS-1200")` from a document on `https://penncoursereview.com` (any page, e.g. `/`, or a `WKUserScript` on that host). Nothing else is needed: no headers, no `credentials` option (`PCF api.js:23-29`). Do not rely on CORS (1.8).
- SPA behaviour to avoid: loading `/course/CODE` in the web view runs the React app, which reads `/accounts/me/` and may redirect (`AuthPage.js:25-29`) and also fetches `/api/base/current/courses/...` for each page (`api.js:59-65`); load a lightweight `https://penncoursereview.com/about` (route exists, `PCF index.js:48`, not behind `TempAuthPage`) or simply `/accounts/me/` itself as the document, and call `fetch` from there.
- Cloudflare / bot challenge: not determinable from source (`PC` and `Platform` configs contain none; `k8s/main.ts:58-68,119` shows plain ingress hosts). **[live]**
- Caching headers (from the code, not observed): `course_plots` is wrapped in `cache_page(24 h)` (`review/urls.py:24-28`), which sets `Cache-Control: max-age=86400` and `Vary: Cookie`; the first authenticated read per session is fresh, later ones may be a day old. `course` has no `cache_page`; Redis caches its topic id and response for 30 days (`views.py:139-159`), refreshed by `precompute_pcr_views` when review data changes. The SPA also persists responses in the browser (`PCF utils/queryClient.js`, `persistOptions`), irrelevant to a script. Our sync should treat reviews as slowly changing (once or twice a term) and key a stored value by `code` plus the response's `latest_semester`.
- Rate limits: none in `PC` (no throttle classes in `REST_FRAMEWORK`, `settings/base.py:195-203`). Still pace reads (e.g. one every few hundred ms) and cap per run.

## 5. Suggested script contract (for the phone, to match `PathScripts` style)

All run on a `https://penncoursereview.com` document and return allowlisted JSON only.

1. `status`: `fetch("/accounts/me/")`, return `{"status": <http status>}` and nothing from the body.
2. `course`: `fetch("/api/review/course/" + CODE)` then return `{status, code, name, aliases, latest_semester, num_semesters, num_sections, num_sections_recent, registration_metrics, average_reviews, recent_reviews}`; **omit `description` unless wanted (large, public course text), and always omit `instructors`.**
3. `plots`: `fetch("/api/review/course_plots/" + CODE)` then return the two plot groups (not `current_add_drop_period`); call only if `registration_metrics`.
4. A page-state script like Smooth's `readiness` that reports host, path and whether a form with a password input is present, so the portal can tell "on the PennKey form", "on Duo", "on a Platform consent page", "on penncoursereview.com".

## 6. Facts that need a live check on a phone

1. The exact first host and path of the PennKey form in this chain (`weblogin.pennkey.upenn.edu` vs `idp.pennkey.upenn.edu`), and that `PennKeyLoginForm` recognises it unchanged.
2. Whether `https://penncoursereview.com/accounts/login/?next=/` really 302s to `platform.pennlabs.org/accounts/authorize/` with `scope=read+introspection`, and what the production `client_id`/`redirect_uri` are (confirms 1.1).
3. **Whether a consent page appears** at step 9 (once, or every time), what it looks like if so, and whether `skip_authorization` is on (1.6). This decides whether the sign-in can be fully hidden.
4. Whether Duo prompts or trust is reused when the web view shares the Canvas data store, and whether Platform's own `sessionid` survives between runs so the PennKey form is skipped.
5. The `Set-Cookie` for PC `sessionid` after the callback: name, `Domain`, `Path`, `Max-Age`/`Expires`, `Secure`, `SameSite`. Actual lifetime (expect 14 days). Whether a second visit within days needs no sign-in at all.
6. That `GET /accounts/me/` returns 200 signed in and 403 signed out (not 401, not a redirect to login), and the exact `Content-Type`.
7. That `GET /api/review/course/CIS-1200` works with just the cookie (no CSRF, no `?token=platform`), the real response shape against section 2.1, and that `instructors` is present (so stripping is needed) and `average_reviews` keys include the extras (`rPercentOpen` etc.).
8. Response size and latency for one course, and whether `course_plots` is slow (it is computed per request when the 24 h cache is cold).
9. 404 for a bad code and for lowercase / spaced codes; 403 mid-run when the session is dropped.
10. Whether any bot protection (Cloudflare, WAF) interferes with a hidden WKWebView or with the `fetch` calls, with and without the mobile Safari UA.
11. That the web view is not bounced to the Canvas Student app or another universal link at any hop (the trap recorded in `CLAUDE.md`); Platform and PCR are not known to publish association files, but confirm.
12. Whether Penn Labs' terms or API documentation (`/api/documentation/`, linked from `PCF pages/AboutPage.js:81`) permit automated per-student reads, and whether a script reading many codes in a row trips any abuse protection. A policy question for the owners, not answerable from source.
