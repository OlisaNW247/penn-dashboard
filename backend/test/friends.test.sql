-- Checks 20261219090000_friends.sql: the Data API roles cannot touch any
-- friends table, the view or function; the phone claim, the boop turn, the
-- code attempts, the rate check and the sweep behave; and deleting a profile
-- or an auth user removes every row about them, on either side. Run after
-- local_auth_stub.sql and every migration.

\set ON_ERROR_STOP on

-- (a) anon and authenticated have no privilege on any friends table, the
-- operator view or any function.
do $$
declare
  t text;
  r text;
  p text;
  f text;
  n integer := 0;
begin
  foreach t in array array[
    'friend_rate_limits', 'friend_email_codes', 'friend_profiles', 'friend_hidden_courses',
    'friend_past_courses', 'friend_matches', 'friend_blocks', 'friend_boops',
    'friend_reports', 'friend_push_tokens', 'friend_reports_open'
  ] loop
    foreach r in array array['anon', 'authenticated'] loop
      foreach p in array array['select', 'insert', 'update', 'delete'] loop
        if has_table_privilege(r, 'public.' || t, p) then
          raise exception '% has % on %', r, p, t;
        end if;
        n := n + 1;
      end loop;
    end loop;
  end loop;
  foreach f in array array[
    'public.friend_rate_check(text,integer,integer)',
    'public.friend_bump_code_attempts(uuid)',
    'public.friend_claim_phone(uuid,text)',
    'public.friend_send_boop(uuid,uuid,text)',
    'public.friend_sweep(timestamptz)'
  ] loop
    foreach r in array array['anon', 'authenticated'] loop
      if has_function_privilege(r, f, 'execute') then
        raise exception '% can execute %', r, f;
      end if;
      n := n + 1;
    end loop;
    if not has_function_privilege('service_role', f, 'execute') then
      raise exception 'service_role cannot execute %', f;
    end if;
  end loop;
  raise notice 'friends: % privilege checks passed', n;
end $$;

set role service_role;

insert into auth.users (id) values
  ('11111111-1111-1111-1111-111111111111'),
  ('22222222-2222-2222-2222-222222222222'),
  ('33333333-3333-3333-3333-333333333333'),
  ('44444444-4444-4444-4444-444444444444'),
  ('55555555-5555-5555-5555-555555555555');

insert into public.friend_profiles (user_id, email, verified_at) values
  ('11111111-1111-1111-1111-111111111111', 'maya1@upenn.edu', now()),
  ('22222222-2222-2222-2222-222222222222', 'noah2@upenn.edu', now()),
  ('33333333-3333-3333-3333-333333333333', 'ana3@seas.upenn.edu', now()),
  ('44444444-4444-4444-4444-444444444444', 'li4@upenn.edu', now()),
  ('55555555-5555-5555-5555-555555555555', 'sam5@upenn.edu', now());

do $$
declare
  u1 constant uuid := '11111111-1111-1111-1111-111111111111';
  u2 constant uuid := '22222222-2222-2222-2222-222222222222';
  u3 constant uuid := '33333333-3333-3333-3333-333333333333';
  u4 constant uuid := '44444444-4444-4444-4444-444444444444';
  u5 constant uuid := '55555555-5555-5555-5555-555555555555';
  h constant text := repeat('a', 64);
  got text;
  ok boolean;
  n integer;
  checks integer := 0;
begin
  -- (b) phone claim: first holds, second is contested, and once the holder
  -- is gone the contested claimant can claim again and hold.
  got := public.friend_claim_phone(u1, h);
  if got <> 'held' then raise exception 'first claim answered %', got; end if;
  got := public.friend_claim_phone(u1, h);
  if got <> 'held' then raise exception 'a re-claim by the holder answered %', got; end if;
  got := public.friend_claim_phone(u2, h);
  if got <> 'contested' then raise exception 'second claim answered %', got; end if;
  if (select phone_hmac from public.friend_profiles where user_id = u2) is not null
     or (select phone_claim_hmac from public.friend_profiles where user_id = u2) <> h then
    raise exception 'a contested claim must hold nothing and keep the claim';
  end if;
  delete from public.friend_profiles where user_id = u1;
  got := public.friend_claim_phone(u2, h);
  if got <> 'held' then raise exception 'claim after the holder left answered %', got; end if;
  if (select phone_claim_hmac from public.friend_profiles where user_id = u2) is not null then
    raise exception 'a held claim must clear phone_claim_hmac';
  end if;
  checks := checks + 6;

  insert into public.friend_profiles (user_id, email, verified_at)
  values (u1, 'maya1@upenn.edu', now());

  -- (c) boop turn: the first send goes, a second from the same sender does
  -- not, the receiver's reply does, and the pair is stored lo < hi.
  if not public.friend_send_boop(u1, u2, 'x1') then raise exception 'first boop was refused'; end if;
  if public.friend_send_boop(u1, u2, 'x2') then raise exception 'a second boop in a row was accepted'; end if;
  if not public.friend_send_boop(u2, u1, 'x3') then raise exception 'the reply was refused'; end if;
  if public.friend_send_boop(u2, u1, 'x4') then raise exception 'a second reply in a row was accepted'; end if;
  if not public.friend_send_boop(u1, u2, 'x5') then raise exception 'the boop after the reply was refused'; end if;
  select count(*) into n from public.friend_boops where user_lo = u1 and user_hi = u2;
  if n <> 1 then raise exception 'the pair has % rows', n; end if;
  if (select last_from from public.friend_boops where user_lo = u1 and user_hi = u2) <> u1
     or (select emoji from public.friend_boops where user_lo = u1 and user_hi = u2) <> 'x5'
     or (select seen_at from public.friend_boops where user_lo = u1 and user_hi = u2) is not null then
    raise exception 'the pair row does not hold the last boop';
  end if;
  checks := checks + 6;

  -- (d) code attempts: counts up, and 0 for an account with no code.
  insert into public.friend_email_codes (user_id, email, code_hmac, expires_at)
  values (u1, 'maya1@upenn.edu', repeat('b', 64), now() + interval '10 minutes');
  if public.friend_bump_code_attempts(u1) <> 1 then raise exception 'first bump was not 1'; end if;
  if public.friend_bump_code_attempts(u1) <> 2 then raise exception 'second bump was not 2'; end if;
  if public.friend_bump_code_attempts(u3) <> 0 then raise exception 'bump with no code was not 0'; end if;
  checks := checks + 3;

  -- (e) rate check trips at the limit.
  ok := public.friend_rate_check('test:k', 2, 3600);
  if not ok then raise exception 'hit 1 refused'; end if;
  ok := public.friend_rate_check('test:k', 2, 3600);
  if not ok then raise exception 'hit 2 refused'; end if;
  ok := public.friend_rate_check('test:k', 2, 3600);
  if ok then raise exception 'hit 3 allowed'; end if;
  checks := checks + 3;

  -- (f) deleting a profile removes the OTHER user's rows about them.
  insert into public.friend_matches (user_id, other_id) values (u1, u3), (u3, u1);
  insert into public.friend_blocks (user_id, blocked_id) values (u1, u3);
  insert into public.friend_reports (reporter_id, reported_id, reason) values (u1, u3, 'other');
  insert into public.friend_push_tokens (token, user_id, environment) values (repeat('c', 64), u3, 'production');
  perform public.friend_send_boop(u1, u3, 'x1');
  delete from public.friend_profiles where user_id = u3;
  if exists (select 1 from public.friend_matches where user_id = u1 or other_id = u1) then
    raise exception 'a match row about the deleted user survived';
  end if;
  if exists (select 1 from public.friend_blocks where user_id = u1) then
    raise exception 'a block row about the deleted user survived';
  end if;
  if exists (select 1 from public.friend_reports where reporter_id = u1) then
    raise exception 'a report row about the deleted user survived';
  end if;
  if exists (select 1 from public.friend_boops where user_lo = u1 and user_hi = u3) then
    raise exception 'a boop row about the deleted user survived';
  end if;
  if exists (select 1 from public.friend_push_tokens where user_id = u3) then
    raise exception 'a push token of the deleted user survived';
  end if;
  if not exists (select 1 from public.friend_profiles where user_id = u1) then
    raise exception 'deleting one profile removed another';
  end if;
  checks := checks + 6;

  -- (g) deleting the auth user removes the profile and its rows.
  delete from auth.users where id = u2;
  if exists (select 1 from public.friend_profiles where user_id = u2) then
    raise exception 'the profile survived its auth user';
  end if;
  if exists (select 1 from public.friend_boops where user_lo = u1 and user_hi = u2) then
    raise exception 'a boop survived its auth user';
  end if;
  checks := checks + 2;

  -- (h) sweep: an expired code and a stale one-sided match go; a stale
  -- mutual pair and a fresh one-sided match stay.
  insert into public.friend_email_codes (user_id, email, code_hmac, expires_at)
  values (u4, 'li4@upenn.edu', repeat('d', 64), now() - interval '1 minute');
  insert into public.friend_matches (user_id, other_id, matched_at, last_seen_at) values
    (u1, u4, now() - interval '200 days', now() - interval '200 days'),
    (u1, u5, now() - interval '200 days', now() - interval '200 days'),
    (u5, u1, now() - interval '200 days', now() - interval '200 days'),
    (u4, u5, now(), now());
  n := public.friend_sweep(now() - interval '90 days');
  if n <> 2 then raise exception 'sweep removed % rows, expected 2', n; end if;
  if exists (select 1 from public.friend_matches where user_id = u1 and other_id = u4) then
    raise exception 'the stale one-sided match survived';
  end if;
  if (select count(*) from public.friend_matches where (user_id = u1 and other_id = u5) or (user_id = u5 and other_id = u1)) <> 2 then
    raise exception 'the mutual pair was swept';
  end if;
  if not exists (select 1 from public.friend_matches where user_id = u4 and other_id = u5) then
    raise exception 'a fresh one-sided match was swept';
  end if;
  if exists (select 1 from public.friend_email_codes where user_id = u4) then
    raise exception 'the expired code survived';
  end if;
  checks := checks + 5;

  raise notice 'friends: % checks passed', checks + 0;
end $$;
