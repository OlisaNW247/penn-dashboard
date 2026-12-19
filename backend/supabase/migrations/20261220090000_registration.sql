-- ---------------------------------------------------------------------
-- Registration and term sections (backend/PROTOCOL.md). Which sections a
-- student is registered in, this term and next, and the meeting times of
-- those terms' sections. `catalog_courses` cannot hold next semester (its
-- key is the course code alone), so `term_sections` is keyed by course AND
-- term. Nothing reads these tables yet.
--
-- `registered_sections` is the student's own and cascades away with the auth
-- user. `term_sections` is public registrar data and has no user id.
-- Service role only: RLS on, no policy for `anon` or `authenticated`.
-- Additive and re-runnable.
-- ---------------------------------------------------------------------

create table if not exists public.registered_sections (
  user_id     uuid not null references auth.users (id) on delete cascade,
  term        text not null check (term ~ '^[0-9]{4}(10|20|30)$'),
  course_code text not null,                       -- 'CIS 2400'
  section_ref text not null,                       -- the phone's opaque reference (a CRN or a section number)
  section_no  text,                                -- '001' once resolved
  activity    text,                                -- 'LEC', 'REC', ...
  updated_at  timestamptz not null default now(),
  primary key (user_id, term, course_code, section_ref)
);

create table if not exists public.term_sections (
  catalog_code text not null,                      -- 'CIS-2400', the form catalog_courses uses
  term         text not null check (term ~ '^[0-9]{4}(10|20|30)$'),
  sections     jsonb not null default '[]',        -- [{crn, no, activity, meetings:[{weekday, startMinutes, endMinutes, room}]}]
  fetched_at   timestamptz not null default now(),
  primary key (catalog_code, term)
);

-- The per-user daily cap on puts: a count and a day, never a course.
create table if not exists public.registration_puts (
  user_id uuid not null references auth.users (id) on delete cascade,
  day     date not null,
  n       int not null default 0,
  primary key (user_id, day)
);

alter table public.registered_sections enable row level security;
alter table public.term_sections enable row level security;
alter table public.registration_puts enable row level security;
revoke all on public.registered_sections from anon, authenticated;
revoke all on public.term_sections from anon, authenticated;
revoke all on public.registration_puts from anon, authenticated;
grant all on public.registered_sections to service_role;
grant all on public.term_sections to service_role;
grant all on public.registration_puts to service_role;

-- Adds one put to the caller's count for a day in ONE statement and answers
-- the new total (the `bump_course_review_uploads` shape).
create or replace function public.bump_registration_puts(p_user uuid, p_day date)
returns int
language sql
security definer
set search_path = public
as $$
  insert into public.registration_puts as u (user_id, day, n)
  values (p_user, p_day, 1)
  on conflict (user_id, day) do update set n = u.n + 1
  returning n;
$$;
revoke all on function public.bump_registration_puts(uuid, date) from public, anon, authenticated;
grant execute on function public.bump_registration_puts(uuid, date) to service_role;

-- Replaces the user's whole set in one transaction (a function body is one).
create or replace function public.replace_registered_sections(p_user uuid, p_rows jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.registered_sections where user_id = p_user;
  insert into public.registered_sections (user_id, term, course_code, section_ref, section_no, activity)
  select p_user, r.term, r.course_code, r.section_ref, r.section_no, r.activity
  from jsonb_to_recordset(coalesce(p_rows, '[]'::jsonb))
    as r(term text, course_code text, section_ref text, section_no text, activity text)
  on conflict do nothing;
end;
$$;
revoke all on function public.replace_registered_sections(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.replace_registered_sections(uuid, jsonb) to service_role;
