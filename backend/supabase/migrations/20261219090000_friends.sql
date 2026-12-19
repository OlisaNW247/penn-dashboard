-- ---------------------------------------------------------------------
-- Friends in your classes (docs/FRIENDS_BACKEND.md; the contract is
-- supabase/functions/_shared/friendsStore.ts). A verified Penn student who
-- opts in is found by the phone numbers in other opted-in students' contacts
-- and sees which classes they share.
--
-- What these tables may hold is the privacy argument:
--   - Only people who use the feature. A contact who is not a verified,
--     visible Smooth user leaves no row and no hash here.
--   - A phone number only as HMAC-SHA256(pepper, SHA-256(E.164)), hex. The
--     pepper is a function secret that never reaches the database, so a
--     dump of these tables cannot be brute-forced back to numbers (the
--     whole space of phone numbers is small enough to try in minutes
--     against a plain hash; that is the wrong design this avoids).
--   - Course codes, names and terms. Never a time, a room or a section.
--   - Email codes only as an HMAC, with an expiry and an attempt count.
--   - Match rows are DIRECTED ("user has other's number"). A candidate
--     exists only when both directions exist, so nobody learns whether a
--     number is registered by uploading it: the enumeration defence.
--
-- Every table hangs off friend_profiles with `on delete cascade`, and
-- friend_profiles hangs off auth.users the same way, so deleting an account
-- removes every row naming the user on EITHER side (their matches, other
-- people's matches to them, boops, blocks, reports, push tokens). The wrong
-- version is a user_id column with no foreign key on the "other" side: the
-- rows about a deleted person would stay in someone else's list.
--
-- Service role only: RLS on, no policy, every grant to anon and
-- authenticated revoked, like course_reviews and the agent tables. Additive
-- and re-runnable (sql-check.sh applies it twice): create ... if not exists,
-- create or replace, and every check constraint is inline in its create
-- table, because a bare `alter table add constraint` fails on the second
-- run.
-- ---------------------------------------------------------------------

-- Rate limits: the agent_rate_check pattern, one row per key. Keys are
-- hashed by the function (`send:e:<hmac>`), never a raw address.
create table if not exists public.friend_rate_limits (
  key          text primary key,
  window_start timestamptz not null default now(),
  count        integer not null default 0
);
create index if not exists friend_rate_limits_window_start_idx on public.friend_rate_limits (window_start);

-- One pending email code per account. Replaced by a resend.
create table if not exists public.friend_email_codes (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  email      text not null,
  code_hmac  text not null,
  expires_at timestamptz not null,
  attempts   integer not null default 0,
  created_at timestamptz not null default now()
);

-- The root row of the feature. `phone_hmac` is the number this profile HOLDS
-- (unique, matched on); `phone_claim_hmac` is a number it asked for while
-- another profile held it (never matched on).
create table if not exists public.friend_profiles (
  user_id          uuid primary key references auth.users (id) on delete cascade,
  email            text not null unique
                     check (email = lower(email) and email ~ '^[^@[:space:]]+@([a-z0-9-]+\.)?upenn\.edu$'),
  verified_at      timestamptz not null,
  first_name       text,
  last_name        text,
  name_source      text check (name_source in ('canvas')),
  name_set_at      timestamptz,
  phone_hmac       text unique check (phone_hmac ~ '^[0-9a-f]{64}$'),
  phone_claim_hmac text check (phone_claim_hmac ~ '^[0-9a-f]{64}$'),
  phone_set_at     timestamptz,
  visible          boolean not null default false,
  class_year       integer,
  suspended_at     timestamptz,
  created_at       timestamptz not null default now()
);

create table if not exists public.friend_hidden_courses (
  user_id uuid not null references public.friend_profiles (user_id) on delete cascade,
  code    text not null,
  primary key (user_id, code)
);

create table if not exists public.friend_past_courses (
  user_id uuid not null references public.friend_profiles (user_id) on delete cascade,
  code    text not null,
  term    text not null,
  primary key (user_id, code, term)
);
create index if not exists friend_past_courses_code_idx on public.friend_past_courses (code);

create table if not exists public.friend_matches (
  user_id      uuid not null references public.friend_profiles (user_id) on delete cascade,
  other_id     uuid not null references public.friend_profiles (user_id) on delete cascade,
  matched_at   timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  confirmed_at timestamptz,
  rejected_at  timestamptz,
  primary key (user_id, other_id),
  check (user_id <> other_id)
);
create index if not exists friend_matches_other_idx on public.friend_matches (other_id);

create table if not exists public.friend_blocks (
  user_id    uuid not null references public.friend_profiles (user_id) on delete cascade,
  blocked_id uuid not null references public.friend_profiles (user_id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, blocked_id),
  check (user_id <> blocked_id)
);
create index if not exists friend_blocks_blocked_idx on public.friend_blocks (blocked_id);

-- One row per unordered pair; only the latest boop is kept (the feature
-- needs whose turn it is, not a history).
create table if not exists public.friend_boops (
  user_lo   uuid not null references public.friend_profiles (user_id) on delete cascade,
  user_hi   uuid not null references public.friend_profiles (user_id) on delete cascade,
  last_from uuid not null,
  emoji     text not null,
  last_at   timestamptz not null,
  seen_at   timestamptz,
  primary key (user_lo, user_hi),
  check (user_lo < user_hi),
  check (last_from in (user_lo, user_hi))
);
create index if not exists friend_boops_hi_idx on public.friend_boops (user_hi);

create table if not exists public.friend_reports (
  id          bigint generated always as identity primary key,
  reporter_id uuid not null references public.friend_profiles (user_id) on delete cascade,
  reported_id uuid not null references public.friend_profiles (user_id) on delete cascade,
  reason      text not null check (reason in ('impersonation', 'harassment', 'not_a_student', 'other')),
  note        text check (char_length(note) <= 500),
  status      text not null default 'open' check (status in ('open', 'actioned', 'dismissed')),
  created_at  timestamptz not null default now()
);
create index if not exists friend_reports_reported_idx on public.friend_reports (reported_id, created_at);
create index if not exists friend_reports_reporter_idx on public.friend_reports (reporter_id);

create table if not exists public.friend_push_tokens (
  token       text primary key,
  user_id     uuid not null references public.friend_profiles (user_id) on delete cascade,
  environment text not null check (environment in ('production', 'development')),
  updated_at  timestamptz not null default now()
);
create index if not exists friend_push_tokens_user_idx on public.friend_push_tokens (user_id);

alter table public.friend_rate_limits   enable row level security;
alter table public.friend_email_codes   enable row level security;
alter table public.friend_profiles      enable row level security;
alter table public.friend_hidden_courses enable row level security;
alter table public.friend_past_courses  enable row level security;
alter table public.friend_matches       enable row level security;
alter table public.friend_blocks        enable row level security;
alter table public.friend_boops         enable row level security;
alter table public.friend_reports       enable row level security;
alter table public.friend_push_tokens   enable row level security;

revoke all on public.friend_rate_limits    from anon, authenticated;
revoke all on public.friend_email_codes    from anon, authenticated;
revoke all on public.friend_profiles       from anon, authenticated;
revoke all on public.friend_hidden_courses from anon, authenticated;
revoke all on public.friend_past_courses   from anon, authenticated;
revoke all on public.friend_matches        from anon, authenticated;
revoke all on public.friend_blocks         from anon, authenticated;
revoke all on public.friend_boops          from anon, authenticated;
revoke all on public.friend_reports        from anon, authenticated;
revoke all on public.friend_push_tokens    from anon, authenticated;

grant all on public.friend_rate_limits    to service_role;
grant all on public.friend_email_codes    to service_role;
grant all on public.friend_profiles       to service_role;
grant all on public.friend_hidden_courses to service_role;
grant all on public.friend_past_courses   to service_role;
grant all on public.friend_matches        to service_role;
grant all on public.friend_blocks         to service_role;
grant all on public.friend_boops          to service_role;
grant all on public.friend_reports        to service_role;
grant all on public.friend_push_tokens    to service_role;

-- Counts one hit and answers whether it is within the limit. One INSERT ...
-- ON CONFLICT DO UPDATE is atomic per key (the row lock makes racing callers
-- count one after the other); an expired window restarts at 1 in the same
-- statement. Same function as agent_rate_check, on this feature's own table
-- so the sweep below can clear it without touching the agent's.
create or replace function public.friend_rate_check(p_key text, p_limit integer, p_window_seconds integer)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  insert into public.friend_rate_limits as r (key, window_start, count)
  values (p_key, now(), 1)
  on conflict (key) do update
    set count = case
          when r.window_start <= now() - make_interval(secs => p_window_seconds) then 1
          else r.count + 1
        end,
        window_start = case
          when r.window_start <= now() - make_interval(secs => p_window_seconds) then now()
          else r.window_start
        end
  returning r.count into v_count;
  return v_count <= p_limit;
end;
$$;

-- Adds one failed attempt to the pending code and answers the new count, in
-- one statement so two racing guesses cannot both read "4" and slip past the
-- limit of five. 0 when there is no pending code.
create or replace function public.friend_bump_code_attempts(p_user uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_attempts integer;
begin
  update public.friend_email_codes
     set attempts = attempts + 1
   where user_id = p_user
  returning attempts into v_attempts;
  return coalesce(v_attempts, 0);
end;
$$;

-- Asks for a number. 'held' when this profile now holds it (or already did),
-- 'contested' when another profile holds it: then the claim is parked in
-- phone_claim_hmac and the caller holds nothing. The unique index on
-- phone_hmac is the arbiter, so two racing claims cannot both hold it: the
-- loser's update raises unique_violation, which is caught and read as
-- contested. The wrong version is a read of "is it taken" followed by a
-- write, which two concurrent first claims both pass.
create or replace function public.friend_claim_phone(p_user uuid, p_hmac text)
returns text
language plpgsql
security definer
set search_path = public
as $$
begin
  if exists (
    select 1 from public.friend_profiles
     where phone_hmac = p_hmac and user_id <> p_user
  ) then
    update public.friend_profiles
       set phone_hmac = null, phone_claim_hmac = p_hmac, phone_set_at = now()
     where user_id = p_user;
    if not found then raise exception 'no friend profile'; end if;
    return 'contested';
  end if;

  begin
    update public.friend_profiles
       set phone_hmac = p_hmac, phone_claim_hmac = null, phone_set_at = now()
     where user_id = p_user;
    if not found then raise exception 'no friend profile'; end if;
    return 'held';
  exception when unique_violation then
    update public.friend_profiles
       set phone_hmac = null, phone_claim_hmac = p_hmac, phone_set_at = now()
     where user_id = p_user;
    return 'contested';
  end;
end;
$$;

-- Sends a boop if it is the sender's turn, in one statement. No row for the
-- pair: inserted. A row whose last_from is the receiver: overwritten (the
-- boop back). A row whose last_from is the sender: nothing changes and the
-- answer is false. The pair is stored as (lo, hi) with lo < hi. uuid
-- comparison in Postgres is bytewise; the TypeScript side orders the ids as
-- strings with `<`, and for canonical lowercase uuids (fixed width, hex
-- digits only, '0'-'9' before 'a'-'f' in both) the two orders agree, so the
-- row the function writes is the row the store reads back.
create or replace function public.friend_send_boop(p_from uuid, p_to uuid, p_emoji text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows integer;
begin
  insert into public.friend_boops as b (user_lo, user_hi, last_from, emoji, last_at, seen_at)
  values (least(p_from, p_to), greatest(p_from, p_to), p_from, p_emoji, now(), null)
  on conflict (user_lo, user_hi) do update
    set last_from = p_from, emoji = p_emoji, last_at = now(), seen_at = null
    where b.last_from <> p_from;
  get diagnostics v_rows = row_count;
  return v_rows > 0;
end;
$$;

-- Deletes what nothing can use any more and answers how many rows went:
-- codes past their expiry, rate rows idle for a day (no window is longer),
-- and match rows older than p_stale_before whose reverse row does not exist
-- (a one-sided upload nobody reciprocated). A mutual pair is kept however
-- old: the friendship needs it.
create or replace function public.friend_sweep(p_stale_before timestamptz)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total integer;
begin
  with a as (
    delete from public.friend_email_codes where expires_at < now() returning 1
  ), b as (
    delete from public.friend_rate_limits where window_start < now() - interval '1 day' returning 1
  ), c as (
    delete from public.friend_matches m
     where m.last_seen_at < p_stale_before
       and not exists (
         select 1 from public.friend_matches r
          where r.user_id = m.other_id and r.other_id = m.user_id
       )
    returning 1
  )
  select (select count(*) from a) + (select count(*) from b) + (select count(*) from c)
    into v_total;
  return v_total;
end;
$$;

revoke all on function public.friend_rate_check(text, integer, integer) from public, anon, authenticated;
revoke all on function public.friend_bump_code_attempts(uuid) from public, anon, authenticated;
revoke all on function public.friend_claim_phone(uuid, text) from public, anon, authenticated;
revoke all on function public.friend_send_boop(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.friend_sweep(timestamptz) from public, anon, authenticated;
grant execute on function public.friend_rate_check(text, integer, integer) to service_role;
grant execute on function public.friend_bump_code_attempts(uuid) to service_role;
grant execute on function public.friend_claim_phone(uuid, text) to service_role;
grant execute on function public.friend_send_boop(uuid, uuid, text) to service_role;
grant execute on function public.friend_sweep(timestamptz) to service_role;

-- The operator's queue: open reports with both addresses and how many
-- different people reported the same profile in the last seven days.
-- security_invoker so the view runs with the caller's rights (anon and
-- authenticated have none on the tables), and revoked outright as well.
create or replace view public.friend_reports_open
with (security_invoker = true) as
select r.id as report_id,
       r.created_at,
       r.reason,
       r.note,
       rp.email as reporter_email,
       r.reported_id as reported_user_id,
       dp.email as reported_email,
       trim(concat_ws(' ', dp.first_name, dp.last_name)) as reported_name,
       (select count(distinct x.reporter_id)
          from public.friend_reports x
         where x.reported_id = r.reported_id
           and x.created_at > now() - interval '7 days') as reporters_7d,
       dp.suspended_at as reported_suspended_at
  from public.friend_reports r
  join public.friend_profiles rp on rp.user_id = r.reporter_id
  join public.friend_profiles dp on dp.user_id = r.reported_id
 where r.status = 'open';
revoke all on public.friend_reports_open from public, anon, authenticated;
grant select on public.friend_reports_open to service_role;
