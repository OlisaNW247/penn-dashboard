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
    'friend_reports', 'friend_push_tokens', 'friend_tombstones', 'friend_block_tombstones',
    'friend_avatars', 'friend_course_instructors', 'friend_reports_open'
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
  ('f21e0000-0000-4000-8000-000000000001'),
  ('f21e0000-0000-4000-8000-000000000002'),
  ('f21e0000-0000-4000-8000-000000000003'),
  ('f21e0000-0000-4000-8000-000000000004'),
  ('f21e0000-0000-4000-8000-000000000005');

-- email_key is a 64-hex mailbox key; the tests use repeat('a1', 32) and the like
-- (a1 to e5 for the five users) in place of a real HMAC.
insert into public.friend_profiles (user_id, email, email_key, verified_at) values
  ('f21e0000-0000-4000-8000-000000000001', 'maya1@upenn.edu', repeat('a1', 32), now()),
  ('f21e0000-0000-4000-8000-000000000002', 'noah2@upenn.edu', repeat('b2', 32), now()),
  ('f21e0000-0000-4000-8000-000000000003', 'ana3@seas.upenn.edu', repeat('c3', 32), now()),
  ('f21e0000-0000-4000-8000-000000000004', 'li4@upenn.edu', repeat('d4', 32), now()),
  ('f21e0000-0000-4000-8000-000000000005', 'sam5@upenn.edu', repeat('e5', 32), now());

do $$
declare
  u1 constant uuid := 'f21e0000-0000-4000-8000-000000000001';
  u2 constant uuid := 'f21e0000-0000-4000-8000-000000000002';
  u3 constant uuid := 'f21e0000-0000-4000-8000-000000000003';
  u4 constant uuid := 'f21e0000-0000-4000-8000-000000000004';
  u5 constant uuid := 'f21e0000-0000-4000-8000-000000000005';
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
    raise exception 'a contested claim must hold nothing new and keep the claim';
  end if;
  delete from public.friend_profiles where user_id = u1;
  got := public.friend_claim_phone(u2, h);
  if got <> 'held' then raise exception 'claim after the holder left answered %', got; end if;
  if (select phone_claim_hmac from public.friend_profiles where user_id = u2) is not null then
    raise exception 'a held claim must clear phone_claim_hmac';
  end if;
  checks := checks + 6;

  insert into public.friend_profiles (user_id, email, email_key, verified_at)
  values (u1, 'maya1@upenn.edu', repeat('a1', 32), now());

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

  -- (i) a contested claim KEEPS the caller's current number (clearing it
  -- would be an oracle for who is registered), and parks the claim.
  got := public.friend_claim_phone(u4, repeat('4', 64));
  if got <> 'held' then raise exception 'u4 claim answered %', got; end if;
  got := public.friend_claim_phone(u5, repeat('5', 64));
  if got <> 'held' then raise exception 'u5 claim answered %', got; end if;
  got := public.friend_claim_phone(u5, repeat('4', 64));
  if got <> 'contested' then raise exception 'u5 contested claim answered %', got; end if;
  if (select phone_hmac from public.friend_profiles where user_id = u5) is distinct from repeat('5', 64)
     or (select phone_claim_hmac from public.friend_profiles where user_id = u5) is distinct from repeat('4', 64) then
    raise exception 'a contested claim must keep the current number and park the claim';
  end if;
  checks := checks + 3;

  -- (j) a suspension survives leaving: the tombstone is written by the
  -- trigger, the same mailbox starts suspended again, the tombstone stays.
  update public.friend_profiles set suspended_at = now() where user_id = u4;
  delete from public.friend_profiles where user_id = u4;
  if (select count(*) from public.friend_tombstones where email_key = repeat('d4', 32)) <> 1 then
    raise exception 'no suspension tombstone after the delete';
  end if;
  insert into public.friend_profiles (user_id, email, email_key, verified_at)
  values (u4, 'li4@seas.upenn.edu', repeat('d4', 32), now());
  if (select suspended_at from public.friend_profiles where user_id = u4) is null then
    raise exception 'a suspended mailbox came back clean';
  end if;
  if (select count(*) from public.friend_tombstones where email_key = repeat('d4', 32)) <> 1 then
    raise exception 'the suspension tombstone did not stay';
  end if;
  begin
    insert into public.friend_profiles (user_id, email, email_key, verified_at)
    values (u3, 'li4@upenn.edu', repeat('d4', 32), now());
    raise exception 'two profiles for one mailbox were accepted';
  exception when unique_violation then
    null;
  end;
  checks := checks + 4;

  -- (k) a block survives either side leaving, in both directions, and the
  -- tombstone is consumed once the block row is back. The rate rows of a
  -- deleted user go too.
  perform public.friend_rate_check('match:' || u5::text, 5, 3600);
  perform public.friend_rate_check('send:u:' || u5::text, 5, 3600);
  insert into public.friend_blocks (user_id, blocked_id) values (u1, u5);
  delete from public.friend_profiles where user_id = u5;
  if (select count(*) from public.friend_block_tombstones
       where blocker_key = repeat('a1', 32) and blocked_key = repeat('e5', 32)) <> 1 then
    raise exception 'no block tombstone after the blocked user left';
  end if;
  if exists (select 1 from public.friend_rate_limits where key like ('%:' || u5::text)) then
    raise exception 'a rate row of the deleted user survived';
  end if;
  insert into public.friend_profiles (user_id, email, email_key, verified_at)
  values (u5, 'sam5@upenn.edu', repeat('e5', 32), now());
  if not exists (select 1 from public.friend_blocks where user_id = u1 and blocked_id = u5) then
    raise exception 'the block did not come back when the blocked user returned';
  end if;
  if exists (select 1 from public.friend_block_tombstones
              where blocker_key = repeat('a1', 32) and blocked_key = repeat('e5', 32)) then
    raise exception 'the block tombstone was not consumed';
  end if;
  delete from public.friend_profiles where user_id = u1;
  if not exists (select 1 from public.friend_block_tombstones
                  where blocker_key = repeat('a1', 32) and blocked_key = repeat('e5', 32)) then
    raise exception 'no block tombstone after the blocker left';
  end if;
  insert into public.friend_profiles (user_id, email, email_key, verified_at)
  values (u1, 'maya1@upenn.edu', repeat('a1', 32), now());
  if not exists (select 1 from public.friend_blocks where user_id = u1 and blocked_id = u5) then
    raise exception 'the block did not come back when the blocker returned';
  end if;
  checks := checks + 6;

  -- (l) sweep removes tombstones older than two years and keeps newer ones.
  delete from public.friend_profiles where user_id = u4;
  update public.friend_tombstones set created_at = now() - interval '3 years';
  insert into public.friend_block_tombstones (blocker_key, blocked_key, created_at)
  values (repeat('a1', 32), repeat('b2', 32), now() - interval '3 years'),
         (repeat('a1', 32), repeat('c3', 32), now())
  on conflict do nothing;
  perform public.friend_sweep(now() - interval '90 days');
  if exists (select 1 from public.friend_tombstones) then
    raise exception 'an old suspension tombstone survived the sweep';
  end if;
  if exists (select 1 from public.friend_block_tombstones where blocked_key = repeat('b2', 32)) then
    raise exception 'an old block tombstone survived the sweep';
  end if;
  if not exists (select 1 from public.friend_block_tombstones where blocked_key = repeat('c3', 32)) then
    raise exception 'a new block tombstone was swept';
  end if;
  checks := checks + 3;

  -- (m) a profile picture: the size check holds in the table itself, and
  -- deleting the profile removes the picture (the cascade is the whole
  -- deletion story for it). u1 exists again from (k).
  insert into public.friend_avatars (user_id, jpeg) values (u1, decode('ffd8ffe0', 'hex'));
  if not exists (select 1 from public.friend_avatars where user_id = u1) then
    raise exception 'the picture was not stored';
  end if;
  begin
    update public.friend_avatars set jpeg = decode(repeat('ff', 70000), 'hex') where user_id = u1;
    raise exception 'a 70000 byte picture was accepted';
  exception when check_violation then
    null;
  end;
  begin
    update public.friend_avatars set jpeg = decode('ffd8ff', 'hex') where user_id = u1;
    raise exception 'a 3 byte picture was accepted';
  exception when check_violation then
    null;
  end;
  delete from public.friend_profiles where user_id = u1;
  if exists (select 1 from public.friend_avatars where user_id = u1) then
    raise exception 'a picture survived its profile';
  end if;
  checks := checks + 4;

  -- (n) a past class's section: 1 to 4 digits or null, nothing else; and the
  -- instructor cache takes a row, replaces it, and refuses a null lecture.
  -- Every earlier profile is gone by now; u3's auth row remains.
  insert into public.friend_profiles (user_id, email, email_key, verified_at)
  values (u3, 'zed9@upenn.edu', repeat('f6', 32), now());
  insert into public.friend_past_courses (user_id, code, term, section) values (u3, 'CIS 2400', 'fall 2025', '001');
  insert into public.friend_past_courses (user_id, code, term, section) values (u3, 'CIS 1200', 'fall 2025', null);
  insert into public.friend_past_courses (user_id, code, term) values (u3, 'MATH 1400', 'fall 2025');
  if (select count(*) from public.friend_past_courses where user_id = u3 and section is null) <> 2 then
    raise exception 'a class with no section was not stored with a null section';
  end if;
  foreach got in array array['abc', '12345', '', '0 1'] loop
    begin
      insert into public.friend_past_courses (user_id, code, term, section) values (u3, 'PHYS 0150', 'fall 2025', got);
      raise exception 'section % was accepted', got;
    exception when check_violation then
      null;
    end;
  end loop;
  checks := checks + 2 + 4;

  insert into public.friend_course_instructors (code, semester, lecture) values ('CIS 2400', '2025C', '{"001": ["1234"]}');
  insert into public.friend_course_instructors (code, semester, lecture) values ('CIS 2400', '2025C', '{"001": ["99"]}')
    on conflict (code, semester) do update set lecture = excluded.lecture, fetched_at = now();
  if (select count(*) from public.friend_course_instructors) <> 1
     or (select lecture ->> '001' from public.friend_course_instructors) <> '["99"]' then
    raise exception 'the instructor cache did not replace its row';
  end if;
  begin
    insert into public.friend_course_instructors (code, semester, lecture) values ('CIS 1200', '2025C', null);
    raise exception 'a null lecture was accepted';
  exception when not_null_violation then
    null;
  end;
  delete from public.friend_profiles where user_id = u3;
  if not exists (select 1 from public.friend_course_instructors where code = 'CIS 2400') then
    raise exception 'the public instructor cache went with a profile';
  end if;
  if exists (select 1 from public.friend_past_courses where user_id = u3) then
    raise exception 'past classes survived their profile';
  end if;
  checks := checks + 3;

  raise notice 'friends: % checks passed', checks + 0;
end $$;
