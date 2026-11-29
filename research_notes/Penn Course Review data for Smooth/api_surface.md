# Penn Labs Penn Courses API: the complete data surface, endpoint by endpoint

Source read: `pennlabs/penn-courses`, default branch, **commit `4111d6f` (4111d6fc2dc274365b17e8730a0c0b7ccd185eaf), committed 2026-11-25 16:12 -0500**, cloned in full and read locally on 2026-11-28. All `[file]` links below point at that commit; `BASE` = `https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend`.
Not reachable from this container: `penncoursereview.com` (curl to `/api/base/health/` returned no connection, code 000) and `web.archive.org` (the egress proxy refused it with 403). So nothing here was confirmed by a live request in this session; the live facts already in `docs/research/degree-data/SOURCES.md` S03 (the 2027A list, 3,462 courses, no sign-in for `/api/base`) stand as the one live confirmation. Everything else is from the code, and the "to probe live" items are listed at the end of each section.

## 1. All URL routes, what they return, and what guards them

### Takeaway
One Django backend serves every Penn Labs course host; the whole `/api/base/` catalogue (courses, sections, ratings averages, attributes, restrictions, status history) and the review **autocomplete** dump are open to anyone, while every real review endpoint (`/api/review/course`, `instructor`, `department`, course-history, `course_plots`), every Plan, Alert and Degree endpoint needs a Penn Labs (Platform, PennKey) login. The project sets no default permission class and no throttling, so "public" means DRF's default `AllowAny`.

### Cited Findings
**Hosts and global settings**
- One `DjangoApplication` named `backend` (2 replicas) is mounted on `penncourseplan.com`, `penncoursealert.com`, `penncoursereview.com`, `penndegreeplan.com` and `penncourses.org`; any host serves the same `/api/...` — [k8s/main.ts](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/k8s/main.ts) (lines ~50-80). An extra route `penncoursereview.com/api/ws` goes to an ASGI app, but `asgi.py` only calls `get_asgi_application()` with no websocket routing — [PennCourses/asgi.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/PennCourses/asgi.py) (so `/api/ws` appears to serve nothing special; unverified live).
- `REST_FRAMEWORK` sets only `COERCE_DECIMAL_TO_STRING: False`, a schema class and three authentication classes (`SessionAuthentication`, `BasicAuthentication`, `accounts.authentication.PlatformAuthentication`); there is **no `DEFAULT_PERMISSION_CLASSES`** (so DRF's default `AllowAny` applies to any view without its own) and **no `DEFAULT_THROTTLE_CLASSES`** — [PennCourses/settings/base.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/PennCourses/settings/base.py) lines 195-203. A grep of the whole backend (tests excluded) for `THROTTLE`, `throttle` or `ratelimit` finds nothing.
- Top-level mounts: `/api/review/`, `/api/plan/`, `/api/alert/`, `/api/degree/`, `/api/base/`, `/api/options/` (from the external `options` package), `/api/openapi/` (`get_schema_view(..., public=True)`), `/api/documentation/` (ReDoc page over that schema), plus `/accounts/me/`, `/accounts/...`, `/admin/`, `/admin/doc/`, `/webhook` — [PennCourses/urls.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/PennCourses/urls.py).
- Authentication is Penn Labs Platform ("Accounts Engine"), an OAuth2 authorization server backed by Penn's Shibboleth; client login routes are like `penncourseplan.com/accounts/login` — [PennCourses/docs_settings.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/PennCourses/docs_settings.py) lines 327-345. The README calls `penncoursereview.com/api/documentation` the place to browse the API docs — [backend/README.md](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/README.md) line 34.

**`/api/base/` (courses app) — all public unless noted** — [courses/urls.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/urls.py), [courses/views.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/views.py)
| Route | View | Returns | Guard |
|---|---|---|---|
| `GET health/` | `Health` | health check | AllowAny |
| `GET {sem}/courses/` | `CourseList` | `CourseListSerializer` list | AllowAny (no `permission_classes`) |
| `GET {sem}/search/courses/` | `CourseListSearch` | same serializer, filtered | AllowAny |
| `GET {sem}/courses/{DEPT-NUM}/` | `CourseDetail` | `CourseDetailSerializer` | AllowAny |
| `GET {sem}/search/sections/?search=` | `SectionList` | `MiniSectionSerializer` list (prefix match on section full code) | AllowAny |
| `GET {sem}/sections/{DEPT-NUM-SEC}/` | `SectionDetail` | `SectionDetailSerializer` | AllowAny |
| `GET {sem}/pre-ngss-requirements/` | `PreNGSSRequirementList` | `{id, code, school, semester, name}` | AllowAny |
| `GET attributes/` | `AttributeList` | `{code, school, description}` | AllowAny |
| `GET restrictions/` | `NGSSRestrictionList` | `{code, restriction_type, inclusive, description}` | AllowAny |
| `GET statusupdate/{DEPT-NUM-SEC}/` | `StatusUpdateView` | `{section, old_status, new_status, created_at, alert_sent}` | AllowAny |
| `GET/POST/DELETE friendship/` | `FriendshipView` | friendships | `IsAuthenticated` (line 556) |
| `GET/PATCH /accounts/me/` | `UserView` | `{username, first_name, last_name, profile{email, phone, push_notifications}, is_staff}` | `IsAuthenticated` (line 491) |
- `{sem}` is `current` (resolved to the admin-set current semester, or `all` if none), `all`, or a code like `2027A` (`BaseCourseMixin.get_semester`, courses/views.py lines 63-95). With `all`, courses are deduplicated to the latest offering per `full_code` and courses with null credits are dropped; `days`, `time` and `instructor_quality` filters are rejected on `all` with a 400 (lines 183-215). `offered_this_semester=true` on `all` keeps courses with an open or closed section in the current semester (lines 230-250).
- `CourseList` pagination is opt-in: no `page`/`page_size` returns the whole list; otherwise 100 per page, `max_page_size` 500 (`OptionalPageNumberPagination`, lines 167-181).

**`/api/review/` (review app)** — [review/urls.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/review/urls.py), [review/views.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/review/views.py)
| Route | View | Guard | Cache |
|---|---|---|---|
| `GET course/{DEPT-NUM}[?semester=]` | `course_reviews` | `@permission_classes([IsAuthenticated])` (line 135) | Redis/DB `CachedReviewResponse`, 30 days |
| `GET course_plots/{DEPT-NUM}[?semester=&instructor_ids=]` | `course_plots` | `IsAuthenticated` (line 354) | `cache_page` 1 day |
| `GET instructor/{id}` | `instructor_reviews` | `IsAuthenticated` (line 498) | `cache_page` 30 days |
| `GET department/{CODE}` | `department_reviews` | `IsAuthenticated` (line 587) | `cache_page` 30 days |
| `GET course/{DEPT-NUM}/{instructor_id}[?semester=]` | `instructor_for_course_reviews` ("course-history") | `IsAuthenticated` (line 675) | `cache_page` 30 days |
| `GET autocomplete` | `autocomplete` | **none — public** (no `permission_classes` decorator, lines 767-778) | `cache_page` 30 days |
- The tests pin this: `NoAuthTestCase` expects **403** for an anonymous client on `course-reviews`, `instructor-reviews`, `department-reviews` and the course-history route — [tests/review/test_api.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/tests/review/test_api.py) lines 928-945. (No anonymous test for `course_plots` was seen; its decorator is the same.)

**`/api/plan/`** — [plan/urls.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/plan/urls.py), [plan/views.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/plan/views.py)
- `schedules/`, `primary-schedules/`, `breaks/` (DRF routers) and `POST recommendations/` all `IsAuthenticated` (lines 101, 212, 464, 669). `GET {schedule_pk}/calendar/` (`CalendarAPIView`) has **no permission class**: it returns any schedule's `.ics` by its integer primary key (lines 835-880) — a per-user artefact, not useful catalogue data, and not something Smooth should touch.

**`/api/alert/`** — [alert/urls.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/alert/urls.py), [alert/views.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/alert/views.py)
- `registrations/` and `registrationhistory/` are the signed-in user's own Penn Course Alert subscriptions, `IsAuthenticated` (lines 311, 624). `webhook` / `/webhook` accept Penn's status pushes and check HTTP Basic credentials against `WEBHOOK_USERNAME/PASSWORD` (`extract_basic_auth`, `accept_webhook`, lines 42-160). No public read of alert data lives here; the public status history is `/api/base/statusupdate/` above.

**`/api/degree/` (Penn Degree Plan)** — [degree/urls.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/degree/urls.py), [degree/views.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/degree/views.py)
- `degrees`, `majors`, `minors`, `dual-programs`, `degreeplans` (+ nested `fulfillments`), `docked`, `onboarding-status`, `beta-invites`, `onboard-from-transcript/{id}`, `satisfied-rule-list/{plan}/{code}/{rule}` are `IsAuthenticated & InPDPBeta`; `beta-access` is `IsAuthenticated`; `beta-requests` and `beta-referrals` are `IsAdminUser` (lines 133-1221). `InPDPBeta` passes only for a `PDPBetaUser` with status APPROVED or a redeemable referral, else raises "Not in the PDP beta." (lines 78-87).

### Inferences
- For Smooth's Supabase server (no Penn Labs account, no user session), the reachable surface is exactly: `/api/base/*` except `friendship/`, plus `/api/review/autocomplete`, plus `/api/openapi/` and `/api/documentation/`. Everything with per-semester review detail, plots or comments is behind a login Smooth does not have and should not borrow.
- Because the five hosts share one backend, `penncoursereview.com/api/base/...` and `penncourseplan.com/api/base/...` return the same data; pick one host and keep it.
- `cache_page` sits outside the DRF view on the login-gated review routes. Django caches only 200/304 responses and keys on `Vary` headers; whether a 200 produced for a bearer-token (cookieless) request could be replayed to an anonymous cookieless request is a question about Penn Labs' deployment, not something to test or rely on. Smooth should treat those routes as login-only, full stop.

### Gaps
- `/api/options/` comes from a package outside this repo (`options.urls`); its fields were not read. (In the frontend it serves runtime flags such as the current semester; unverified.)
- Whether an ingress-level rate limit exists (Traefik middleware, Cloudflare) is not visible in the repo; the only ingress middleware named is an HTTP-to-HTTPS redirect (`default-redirect-http@kubernetescrd`, k8s/main.ts).

### To probe live
- `GET https://penncoursereview.com/api/openapi/` → JSON with `paths`; confirm the route list above and read the `security`/tag text for each.
- `GET https://penncoursereview.com/api/review/autocomplete` (no auth) → 200 with `courses`, `departments`, `instructors`.
- `GET https://penncoursereview.com/api/review/course/CIS-1200` (no auth) → expect 403 `{"detail": "Authentication credentials were not provided."}`.
- `GET https://penncoursereview.com/api/base/current/sections/CIS-1200-001/` → expect 200 with the section fields below.
- `GET https://penncoursereview.com/api/options/` → record the keys.

## 2. Course-level and section-level fields

### Takeaway
Public course records carry ten fields in the list and fifteen in the detail; public section records carry status, capacity, meetings with rooms (and coordinates on request), instructors with ids, the four rating averages computed for that section's own instructors, associated sections and the Penn Course Alert watcher count. Actual enrollment, CRN and per-crosslist enrollment are stored but never serialised.

### Cited Findings
- **Course list** (`CourseListSerializer.Meta.fields`): `id` (= `full_code`, e.g. `CIS-1200`), `title`, `description`, `semester`, `num_sections` (count of prefetched sections), `course_quality`, `instructor_quality`, `difficulty`, `work_required`, `recommendation_score`, `credits` — [courses/serializers.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/serializers.py) lines 262-346.
- `recommendation_score` is `null` unless the request is authenticated: the view only adds `user_vector`/`curr_course_vectors_dict` to the context when `request.user.is_authenticated`, and the serializer returns the cosine similarity of the course vector and the user's vector — [courses/views.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/views.py) lines 283-310; serializer lines 287-312.
- **Course detail** (`CourseDetailSerializer`): the list fields minus `num_sections`/`recommendation_score`, plus `syllabus_url`, `prerequisites`, `crosslistings` (list of `full_code` strings, excluding itself), `pre_ngss_requirements` (`{id, code, school, semester, name}`), `attributes` (`{code, school, description}`), `restrictions` (`{code, restriction_type, inclusive, description}`), `sections` (full `SectionDetailSerializer`) — serializers lines 349-435. (SOURCES S03 did not list `restrictions` in the detail; it is in the field list at this commit.)
- `CourseDetail` accepts `?check_offered_in=CIS-1210@2022A` (404 unless the course's topic was offered under that code that semester) and `?include_location=true` (adds building coordinates to meetings) — courses/views.py lines 319-420.
- **Which sections appear inside a course**: only those with `credits` not null and `status` `O` or `C` (cancelled `X` and unlisted sections are dropped) — courses/views.py lines 216-228 (list) and 380-395 (detail).
- **Section detail** (`SectionDetailSerializer.Meta.fields`): `id` (full code, `CIS-1200-001`), `status`, `activity`, `credits`, `capacity`, `semester`, `meetings`, `instructors` (`{id, name}`), `course_quality`, `instructor_quality`, `difficulty`, `work_required`, `associated_sections` (`{id, activity}` for every section of the course that semester), `registration_volume` — serializers lines 150-220. `meetings` items are `{day, start, end, room}` (`MeetingSerializer`), or `{day, start, end, room, latitude, longitude}` with `include_location` (`MeetingWithBuildingSerializer`) — lines 21-66.
- **Mini section** (section search): `section_id`, `status`, `activity`, `meeting_times` (a stored text field), `instructors`, `course_code`, `course_title`, `semester`, `registration_volume` — serializers lines 86-141.
- `status` choices are `O` Open, `C` Closed, `X` Cancelled — [courses/models.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/models.py) lines 648-651. `registration_volume` is "The number of active PCA registrations watching this section" — models.py lines 861-864.
- **Stored but not exposed by any public serializer**: `crn`, `code_specific_enrollment`, `code_specific_capacity`, `enrollment`, `num_meetings`, `has_reviews`, `has_status_updates`, `ngss_restrictions`/`pre_ngss_restrictions` on the section — models.py lines 709-852 versus the serializer field lists above. (`enrollment` does surface, averaged, as `final_enrollment` inside the login-gated review responses; section 3.)
- **Search filters** on `{sem}/search/courses/` (`CourseSearchFilterBackend`): `attributes` (a boolean expression over attribute codes, parsed with a grammar supporting AND/OR/NOT), `pre_ngss_requirements`, `cu` (credit choices), `activity`, `course_quality`, `instructor_quality`, `difficulty` (each `min-max`, minimum excluded), `is_open`, `rule_ids` (degree rules), `departments`, plus meeting filters `days` and `time`, and a schedule-fit filter that needs the user's schedule — [courses/filters.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/filters.py) lines 16-380; `search` is the free-text parameter — [courses/search.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/search.py) line 30. `work_required` is not among the bound filters.
- The `school` on an attribute is inferred by Penn Labs from the code (`identify_school`), per SOURCES S03; not re-read here.

### Inferences
- For Smooth, the section detail is the richest public record: room, meeting days and times, instructor ids (which key the gated instructor pages), open/closed, capacity and how many PCA users are watching. That is everything the `sync` catalog already uses plus `capacity`, `registration_volume` and coordinates.
- `capacity` without `enrollment` gives no seats-remaining figure from the public API; only `status` (open/closed) says whether a seat exists.

### Gaps
- `prerequisites` content: SOURCES S03 found `""` for BEPP 2500 and CIS 4000; the model's help text and how often it is filled were not counted here.
- `syllabus_url` is set by the registrar import; how many courses carry one was not counted.

### To probe live
- `GET /api/base/2027A/courses/CIS-1200/?include_location=true` → check `sections[].meetings[].latitude/longitude` and `restrictions`.
- `GET /api/base/2027A/search/courses/?attributes=WUGE&difficulty=0-2.5&is_open=true` → confirm the filter grammar.
- `GET /api/base/2027A/courses/?page=1&page_size=500` → confirm `{count, next, previous, results}` pagination.

## 3. Review endpoints: what they return, how the public aggregates are computed

### Takeaway
Penn Labs holds sixteen rating fields per section-instructor review (0-4 scale), response counts, enrollment and free-text comments, all imported from ISC's evaluation dumps; anonymous callers get only the four headline averages (course quality, instructor quality, difficulty, work required) on course and section records, computed as an unweighted mean of per-review averages across every semester of the course's lineage and refreshed daily. All per-semester, per-instructor, distributional and comment data needs a login.

### Cited Findings
**What a review is**
- `Review` = one section × one instructor with `enrollment`, `responses`, `form_type`, `comments` (TextField); scores live in `ReviewBit` rows `{field, average, median, stddev, rating0..rating4}`; averages "range from 0 to 4" — [review/models.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/review/models.py).
- The sixteen fields: `instructor_quality`, `course_quality`, `communication_ability`, `stimulate_interest`, `instructor_access`, `difficulty`, `work_required`, `ta_quality`, `readings_value`, `amount_learned`, `recommend_major`, `recommend_nonmajor`, `abilities_challenged`, `class_pace`, `instructor_effective`, `native_ability` (`REVIEW_BIT_LABEL`, mapped from ISC columns like `RCOURSEQUALITY`) — review/models.py.

**How the public four are computed**
- `Course.with_reviews` and `Section.with_reviews` read four stored columns `precompute_course_quality`, `precompute_instructor_quality`, `precompute_difficulty`, `precompute_work_required` (DecimalField, 3 decimals) — courses/models.py lines 131-151, 304-318, 593-595, 875-886.
- They are written by `cache_course_reviews`: for courses with `course_reviews()`, which averages `ReviewBit.average` for each field over all reviews whose section's course shares the course's **topic** (Penn Labs' lineage across renumberings, e.g. CIS-120 → CIS-1200), with `review__responses__gt=0`; for sections with `sections_with_reviews()`, the same but restricted to reviews of that topic by **the section's own instructors** — [courses/management/commands/cache_course_reviews.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/management/commands/cache_course_reviews.py); courses/models.py lines 92-128; [review/annotations.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/review/annotations.py) lines 40-100 (`review_averages`: `Subquery(ReviewBit...filter(field=field, review__responses__gt=0).annotate(avg=Avg("average")))`).
- So the public number is a plain `AVG` over ReviewBit rows: each section-instructor review counts once, whatever its number of responses, and every semester ever reviewed counts equally (no recency weighting, no response weighting). `extra_metrics=False` here, so no enrollment or registration metric is precomputed.
- `cache_course_reviews` runs as a daily CronJob at hour 10 (`cronTime.everyDayAt(10)`), and is also called at the end of `registrarimport` and `iscimport` — k8s/main.ts lines ~137-141; [courses/management/commands/registrarimport.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/management/commands/registrarimport.py) line 51; [review/management/commands/iscimport.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/review/management/commands/iscimport.py) line 309.

**Login-gated review responses** (review/views.py)
- `course/{code}`: `{code, last_offered_sem_if_superceded, name, description, aliases (crosslisting codes), historical_codes [{full_code, semester, branched_from}], latest_semester, num_sections, num_sections_recent, instructors {<id>: {id, name, average_reviews, recent_reviews, latest_semester, num_semesters}}, registration_metrics (bool), average_reviews, recent_reviews, num_semesters}` — lines 187-310; `get_average_and_recent_dict_single` and `aggregate_reviews` in [review/util.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/review/util.py) lines 68-88, 160-206. `average_reviews`/`recent_reviews` carry all sixteen fields plus `final_enrollment`, `percent_open`, `num_openings`, `filled_in_adv_reg` (`extra_metrics=True`).
- "recent" = the most recent semester that has reviews for the match (`annotate_with_matching_reviews(most_recent=True)` filters to `Max(section__course__semester)`) — review/annotations.py lines 210-260.
- Extra metrics, defined in `review_averages`: `final_enrollment` = mean `Review.enrollment`; `percent_open` = mean of each section's share of the add/drop period spent open; `num_openings` = mean count of closed→open status updates during add/drop; `filled_in_adv_reg` = share of sections already closed when add/drop began — review/annotations.py lines 60-180. They are computed only over sections passing `extra_metrics_section_filters_pcr`: capacity > 0, not summer, has status updates, not a permit-only section, not a waitlist department, before the current semester, not cancelled — review/views.py lines 62-91.
- `instructor/{id}`: `{name, num_sections, num_sections_recent, courses {<code>: {full_code, code, name, average_reviews, recent_reviews, num_semesters, latest_semester}}, average_reviews, recent_reviews, num_semesters, latest_semester}` — lines 499-560.
- `department/{code}`: `{code, name, courses {<code>: {id, code, name, average_reviews, recent_reviews, latest_semester, num_semesters}}}` — lines 588-636.
- `course/{code}/{instructor_id}` (course-history): `{instructor {id, name}, course_code, sections [{course_code, course_name, activity, semester, forms_returned (responses), forms_produced (enrollment), ratings {all sixteen}, comments}]}` — lines 676-764. **This is the only route that returns `comments`.**
- Comments are loaded separately from a CSV (optionally from an S3 bucket) by `loadcomments`, keyed by department, course, section and semester — [review/management/commands/loadcomments.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/review/management/commands/loadcomments.py).
- `autocomplete` (public): `{courses [{title: "[(Fall 2023) ]CIS-1200", desc: [title], url: "/course/CIS-1200/2027A"}], departments [{title: code, desc: name, url}], instructors [{title: name, desc: "CIS,MATH" (departments taught in), url: "/instructor/{id}"}]}` — lines 778-877. It lists every course and instructor that has reviews or a non-recitation listed section.

**Where reviews come from**
- `iscimport` imports "the zip of mysqldump files that we get from ISC every semester": tables `Eval Ratings Summary`, `Eval Ratings Summary History`, `Eval Ratings Detail`, `Crosslist Summary`, `Course Descriptions`; it refuses to import the current semester (`assert_semesters_not_current`) and then reruns `precompute_pcr_views` and `cache_course_reviews` — review/management/commands/iscimport.py lines 1-50, 300-310.

### Inferences
- Anonymous Smooth can show "course quality 3.1 / difficulty 2.8 / work 3.0 (0-4)" per course and per section (the section value is instructor-specific), but cannot say which semester it came from, how many students answered, or how it changed over time.
- The course aggregate mixes every instructor and every year of a lineage, so a course whose instructor changed recently can read very differently from what the next class will be; the section-level value (same instructor, all years) is the better signal when the instructor is known.
- Unweighted averaging means a 3-response seminar section weighs as much as a 300-response lecture; the numbers are rough rankings, not estimates of a typical student's experience.

### Gaps
- How far back the review data goes is not stated in code or README; it depends on what ISC's "Summary History" table holds. Not settled.
- `form_type` meaning (the evaluation form version) is not documented in the files read.
- Whether ISC's dump or Penn's policy restricts publishing comments was not found.

### To probe live
- `GET /api/review/autocomplete` → count courses and instructors; the oldest `(Fall 20xx)` prefix gives a lower bound on history.
- `GET /api/base/2027A/courses/CIS-1200/` vs `GET /api/base/2027A/sections/CIS-1200-001/` → compare the course-level and section-level `course_quality` to see the instructor restriction at work.

## 4. Penn Course Alert data: percent open, demand, status updates

### Takeaway
The only public alert-derived data is the per-section status change log for the current semester's add/drop period and the watcher count `registration_volume`; the "percent open", "demand distribution" plots and the four registration metrics are inside the login-gated review endpoints.

### Cited Findings
- `GET /api/base/statusupdate/{DEPT-NUM-SEC}/` (public) returns `StatusUpdate` rows `{section, old_status, new_status, created_at, alert_sent}`, filtered to the **current semester** and `in_add_drop_period=True`, oldest first — courses/views.py lines 500-534; serializer lines 479-495.
- `registration_volume` (public, on every section) = active PCA registrations watching the section — courses/models.py lines 861-864.
- `course_plots/{code}` (login) returns `{code, current_add_drop_period {start, end}, average_plots {pca_demand_plot_since_semester, pca_demand_plot_num_semesters, pca_demand_plot, percent_open_plot_since_semester, percent_open_plot_num_semesters, percent_open_plot}, recent_plots {same keys}}`; demand plots are binned at 0.005 of the add/drop period; `?instructor_ids=1,2` narrows the sections — review/views.py lines 355-457.
- `registrations/` and `registrationhistory/` are the signed-in user's own alert subscriptions, `IsAuthenticated` — alert/views.py lines 165-311, 594-631.

### Inferences
- From the public status log Smooth could compute its own "how often did this section reopen during add/drop" for the current semester only; past semesters' plots need the gated endpoint.

### Gaps
- `alertstats` (daily at 20:00, `--slack`) posts stats to Slack; it has no API route.

### To probe live
- `GET /api/base/current/statusupdate/` is not a route; the correct one is `GET /api/base/statusupdate/CIS-1200-001/` → expect `[]` outside add/drop.

## 5. Freshness, history, rate limits, documentation

### Takeaway
Catalogue data for one semester (the admin-set "current" one, which is the registration semester) is re-imported daily from Penn's OpenData API, open/closed status is re-read every five minutes from Path@Penn's own course search plus Penn's push webhook, ratings averages are recomputed daily, and reviews arrive once a semester by a manual ISC import; no rate limit is configured in the app.

### Cited Findings
- CronJobs: `registrarimport` daily at hour 8; `cache_course_reviews` daily at hour 10; `alertstats 1 --slack` daily at hour 20; `sync_path_status --slack` every 5 minutes — k8s/main.ts lines ~128-156 (`cronTime.everyDayAt(...)`; the cluster's timezone is not stated).
- `registrarimport` imports the current semester only (from `get_current_semester()`), sets all statuses with status updates, recomputes parent courses and soft state, and when the semester is a fall (`C`) also imports the summer (`B`) — registrarimport.py lines 13-40. It calls OpenData at `OPEN_DATA_API_BASE/v1/course_section_search`, `course_section_status/{semester}/all`, `course_section_search_parameters` — [courses/registrar.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/registrar.py) lines 31-95. OpenData needs OAuth2 client credentials, which anyone can register for at Penn's public REST accounts page — README lines 75-103.
- `sync_path_status` POSTs `https://courses.upenn.edu/api/?page=fose&route=search` per department with a browser-like header set, maps Path's `stat` (`A`→O, `F`→C, else X) and forwards changes to `https://penncoursealert.com/webhook` — [courses/management/commands/sync_path_status.py](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/backend/courses/management/commands/sync_path_status.py) lines 36-170.
- Reviews: `iscimport` once per semester from ISC's dump, never for the current semester (section 3).
- No throttle classes anywhere in the backend (section 1).
- Docs: ReDoc at `/api/documentation/`, schema at `/api/openapi/`, generated from the code (`PcxAutoSchema`) — PennCourses/urls.py; README line 35.

### Inferences
- A course offered next term appears in Penn Labs only once Penn Labs' admin switches the current semester (SOURCES S03's 2027A list on 2026-11-16 shows that switch had happened by then); earlier semesters stay queryable by code but are no longer refreshed.
- For Smooth's `sync` catalogue fetch, re-reading a course more than once a day buys nothing except fresher `status`, and status is the one field that moves every five minutes.
- Without an app-level rate limit, Smooth should still cap itself (the 2026-11-16 dry run read 2,218 courses in 7.7 s); the list endpoint (~4 MB for 2027A) in one request is cheaper than thousands of detail calls.

### Gaps
- Whether Cloudflare or Traefik adds a limit in front: not in the repo.

### To probe live
- `GET /api/base/current/courses/?page_size=1` → the `semester` of the first result names the current semester.
- Read `Retry-After`/`RateLimit-*` headers on a burst of 20 list calls from the GitHub runner, never from a student's phone.

## 6. Licence and terms of use

### Takeaway
The code is MIT-licensed; no data licence, terms of use or statement about third-party API use appears anywhere in the repository, and the live sites and the Wayback Machine could not be read from here.

### Cited Findings
- `LICENSE`: "MIT License, Copyright (c) 2020 Penn Labs" — [LICENSE](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/LICENSE).
- The root README only says the API docs are at `/api/documentation` — [README.md](https://github.com/pennlabs/penn-courses/blob/4111d6fc2dc274365b17e8730a0c0b7ccd185eaf/README.md) lines 34-35. `openapi_description` explains that the API exists to "help us build integrations between our Courses products" and describes Platform authentication; no usage terms — PennCourses/docs_settings.py around line 325.
- The underlying course data is Penn's (OpenData, Path@Penn); review data is ISC's evaluation export to Penn Labs (iscimport help text).

### Inferences
- Using the public `/api/base` endpoints is technically open and unthrottled, but nothing grants Smooth a right to the data; the courteous path is an email to Penn Labs before shipping anything that leans on it, and attribution ("ratings from Penn Course Review").
- Using a student's Penn Labs login on their behalf to reach the gated review endpoints would mean handling a second Penn credential and redistributing evaluation data Penn Labs chose to gate; it should not be done without Penn Labs' agreement.

### Gaps
- Site footers and any terms page on penncoursereview.com / penncourseplan.com: unreachable (live host and web.archive.org both refused from this container). Read them from a GitHub runner or a browser.
- Whether Penn's evaluation-data policy (ISC / Provost) restricts redistribution of course-evaluation numbers: not found.

### To probe live
- `GET https://penncoursereview.com/` and `https://penncourseplan.com/` → read the footer for a terms or privacy link.
- `GET https://penncoursereview.com/api/openapi/` → read `info` for `termsOfService`, `license`, `contact` (DRF's `get_schema_view` here passes only `title` and `description`, so expect none).
