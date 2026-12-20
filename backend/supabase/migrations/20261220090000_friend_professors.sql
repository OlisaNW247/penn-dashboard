-- ---------------------------------------------------------------------
-- Friends: "took it with your professor" (docs/FRIENDS_BACKEND.md, "Same
-- professor"; the contract is supabase/functions/_shared/friendsStore.ts).
--
-- Two additions, both re-runnable (sql-check.sh applies this file twice):
--
-- 1. friend_past_courses.section: the section number ("001") the phone read
--    from Canvas for a past class. It is stored only so the server can tell
--    a friend they had the professor you have now; no answer ever carries it.
--    The check keeps it to 1 to 4 digits in the table itself, as a second
--    line behind friends.ts, which keeps the class and drops a bad section.
--
-- 2. friend_course_instructors: a cache of Penn Labs' public course answer,
--    reduced to lecture section number -> instructor keys (Penn Labs
--    instructor id, else the lowercased name). Public course data and no user
--    id, so nothing here belongs to anyone and a profile delete has nothing
--    to remove. A past semester cannot change, which is why the function
--    refetches an empty row only after a week. Service role only: RLS on, no
--    policy, every grant to anon and authenticated revoked, like the other
--    friends tables.
-- ---------------------------------------------------------------------

alter table public.friend_past_courses
  add column if not exists section text;

-- `add column if not exists ... check (...)` is skipped whole when the column
-- exists, so the check is its own idempotent step.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.friend_past_courses'::regclass
      and conname = 'friend_past_courses_section_check'
  ) then
    alter table public.friend_past_courses
      add constraint friend_past_courses_section_check
      check (section is null or section ~ '^[0-9]{1,4}$');
  end if;
end $$;

create table if not exists public.friend_course_instructors (
  code       text not null,
  semester   text not null,
  lecture    jsonb not null,
  fetched_at timestamptz not null default now(),
  primary key (code, semester)
);

alter table public.friend_course_instructors enable row level security;
revoke all on public.friend_course_instructors from anon, authenticated;
grant all on public.friend_course_instructors to service_role;
