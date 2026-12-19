-- ---------------------------------------------------------------------
-- Friends: optional profile pictures (docs/FRIENDS_BACKEND.md, "Profile
-- pictures"; the contract is supabase/functions/_shared/friendsStore.ts).
--
-- One small JPEG per profile, resized on the phone, 64 KB at most. The
-- picture hangs off friend_profiles with `on delete cascade`, which is the
-- point: leaving friends, an operator's delete, delete-account and the
-- auth-user cascade all remove the picture with no extra code, exactly like
-- every other friends row. The wrong version is a column on an unrelated
-- table or a Storage object, which a profile delete would leave behind.
--
-- The size check lives in the table as well as in the function, so a bug in
-- either cannot store a megabyte. Service role only: RLS on, no policy, every
-- grant to anon and authenticated revoked, like the other friends tables.
-- Additive and re-runnable (sql-check.sh applies it twice): create table if
-- not exists, the check inline in the create table.
-- ---------------------------------------------------------------------

create table if not exists public.friend_avatars (
  user_id    uuid primary key references public.friend_profiles (user_id) on delete cascade,
  jpeg       bytea not null check (octet_length(jpeg) between 4 and 65536),
  updated_at timestamptz not null default now()
);

alter table public.friend_avatars enable row level security;
revoke all on public.friend_avatars from anon, authenticated;
grant all on public.friend_avatars to service_role;
