-- ---------------------------------------------------------------------
-- Course reviews (docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md). Penn Course
-- Review's course-level numbers, read by a student's phone with their own
-- sign-in and pooled here so classmates share one copy.
--
-- What this table may hold is the privacy argument: course-level ratings,
-- registration metrics and plot points, and NOTHING else. No user id, no
-- instructor name or id, no comment. `course_reviews` has no user column on
-- purpose; who uploaded is visible only as a per-user daily counter in
-- `course_review_uploads`, which carries a count and a day and never says
-- which course. The function allowlists every key before it writes.
--
-- Service role only, like the other private tables: RLS on, no policy for
-- `anon` or `authenticated`. Additive and re-runnable.
-- ---------------------------------------------------------------------

create table if not exists public.course_reviews (
  code               text primary key,                       -- Penn Labs canonical, e.g. 'CIS-1200'
  aliases            text[] not null default '{}',           -- other codes that resolve to it (crosslists, old numbers, the code the phone asked for)
  missing            boolean not null default false,         -- Penn Course Review answered 404: a tombstone, no ratings
  name               text,
  latest_semester    text,
  num_semesters      int,
  num_sections       int,
  num_sections_recent int,
  average            jsonb,                                  -- allowlisted rating keys only
  recent             jsonb,
  registration       jsonb,
  plots              jsonb,
  fetched_at         timestamptz not null default now(),
  uploads            int not null default 1
);
create index if not exists course_reviews_aliases_idx on public.course_reviews using gin (aliases);

create table if not exists public.course_review_uploads (
  user_id uuid not null references auth.users (id) on delete cascade,
  day     date not null,
  n       int not null default 0,
  primary key (user_id, day)
);

alter table public.course_reviews enable row level security;
alter table public.course_review_uploads enable row level security;
revoke all on public.course_reviews from anon, authenticated;
revoke all on public.course_review_uploads from anon, authenticated;
grant all on public.course_reviews to service_role;
grant all on public.course_review_uploads to service_role;

-- Adds to the caller's count for a day in ONE statement and answers the new
-- total, so two concurrent uploads cannot both read "299" and slip past the
-- cap. Service role only: an anon caller through /rest/v1/rpc must not be
-- able to burn another student's quota.
create or replace function public.bump_course_review_uploads(p_user uuid, p_day date, p_by int)
returns int
language sql
security definer
set search_path = public
as $$
  insert into public.course_review_uploads as u (user_id, day, n)
  values (p_user, p_day, p_by)
  on conflict (user_id, day) do update set n = u.n + excluded.n
  returning n;
$$;
revoke all on function public.bump_course_review_uploads(uuid, date, int) from public, anon, authenticated;
grant execute on function public.bump_course_review_uploads(uuid, date, int) to service_role;
