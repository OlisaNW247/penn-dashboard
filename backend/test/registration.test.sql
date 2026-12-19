-- registration: only the service role reads or writes; the primary key, the
-- term check, the replace function and the cascade hold. 2026-12-20.
do $$
declare n int;
begin
  insert into auth.users (id) values ('00000000-0000-0000-0000-0000000000d1') on conflict do nothing;

  if not (select relrowsecurity from pg_class where oid = 'public.registered_sections'::regclass) then raise exception 'rls off on registered_sections'; end if;
  if not (select relrowsecurity from pg_class where oid = 'public.term_sections'::regclass) then raise exception 'rls off on term_sections'; end if;
  if exists (select 1 from pg_policies where tablename in ('registered_sections', 'term_sections', 'registration_puts')) then
    raise exception 'a policy exists';
  end if;
  if has_table_privilege('anon', 'public.registered_sections', 'select') then raise exception 'anon can read registered_sections'; end if;
  if has_table_privilege('authenticated', 'public.registered_sections', 'select') then raise exception 'authenticated can read registered_sections'; end if;
  if has_table_privilege('anon', 'public.term_sections', 'select') then raise exception 'anon can read term_sections'; end if;
  if has_table_privilege('authenticated', 'public.term_sections', 'select') then raise exception 'authenticated can read term_sections'; end if;
  if has_function_privilege('authenticated', 'public.replace_registered_sections(uuid, jsonb)', 'execute') then raise exception 'authenticated can replace'; end if;
  if has_function_privilege('authenticated', 'public.bump_registration_puts(uuid, date)', 'execute') then raise exception 'authenticated can bump'; end if;

  -- The counter adds.
  n := public.bump_registration_puts('00000000-0000-0000-0000-0000000000d1', '2026-12-20');
  if n <> 1 then raise exception 'first bump gave %', n; end if;
  n := public.bump_registration_puts('00000000-0000-0000-0000-0000000000d1', '2026-12-20');
  if n <> 2 then raise exception 'second bump gave %', n; end if;

  -- Replace: a second call leaves only its own rows.
  perform public.replace_registered_sections('00000000-0000-0000-0000-0000000000d1',
    '[{"term":"202710","course_code":"CIS 2400","section_ref":"12345","section_no":"001","activity":"LEC"},
      {"term":"202710","course_code":"CIS 2400","section_ref":"12377","section_no":null,"activity":null}]'::jsonb);
  select count(*) into n from public.registered_sections where user_id = '00000000-0000-0000-0000-0000000000d1';
  if n <> 2 then raise exception 'replace stored %', n; end if;
  perform public.replace_registered_sections('00000000-0000-0000-0000-0000000000d1',
    '[{"term":"202630","course_code":"ACCT 1010","section_ref":"23456","section_no":"002","activity":"LEC"}]'::jsonb);
  select count(*) into n from public.registered_sections where user_id = '00000000-0000-0000-0000-0000000000d1';
  if n <> 1 then raise exception 'second replace left %', n; end if;

  -- The primary key refuses a duplicate.
  begin
    insert into public.registered_sections (user_id, term, course_code, section_ref)
    values ('00000000-0000-0000-0000-0000000000d1', '202630', 'ACCT 1010', '23456');
    raise exception 'duplicate primary key was accepted';
  exception when unique_violation then null;
  end;

  -- The term check refuses a bad code.
  begin
    insert into public.registered_sections (user_id, term, course_code, section_ref)
    values ('00000000-0000-0000-0000-0000000000d1', '202640', 'ACCT 1010', 'x');
    raise exception 'bad term was accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.term_sections (catalog_code, term) values ('CIS-2400', '2027A');
    raise exception 'bad term accepted in term_sections';
  exception when check_violation then null;
  end;

  -- term_sections: one row per (course, term); next semester fits beside this one.
  insert into public.term_sections (catalog_code, term) values ('CIS-2400', '202630'), ('CIS-2400', '202710');
  begin
    insert into public.term_sections (catalog_code, term) values ('CIS-2400', '202710');
    raise exception 'duplicate term_sections key accepted';
  exception when unique_violation then null;
  end;

  -- Deleting the auth user cascades.
  delete from auth.users where id = '00000000-0000-0000-0000-0000000000d1';
  select count(*) into n from public.registered_sections where user_id = '00000000-0000-0000-0000-0000000000d1';
  if n <> 0 then raise exception 'cascade left % rows', n; end if;
  select count(*) into n from public.registration_puts where user_id = '00000000-0000-0000-0000-0000000000d1';
  if n <> 0 then raise exception 'cascade left % put rows', n; end if;

  raise notice 'registration: 16 checks passed';
end $$;
