-- course_reviews: only the service role reads or writes; the daily counter is
-- atomic and adds. 2026-11-28.
do $$
declare n int;
begin
  insert into auth.users (id) values ('00000000-0000-0000-0000-0000000000c1') on conflict do nothing;
  n := public.bump_course_review_uploads('00000000-0000-0000-0000-0000000000c1', '2026-11-28', 5);
  if n <> 5 then raise exception 'first bump gave %', n; end if;
  n := public.bump_course_review_uploads('00000000-0000-0000-0000-0000000000c1', '2026-11-28', 7);
  if n <> 12 then raise exception 'second bump gave %', n; end if;
  insert into public.course_reviews (code, aliases) values ('CIS-1200', '{CIS-120}');
  if not exists (select 1 from public.course_reviews where aliases && '{CIS-120}') then
    raise exception 'alias overlap lookup failed';
  end if;
  if has_table_privilege('anon', 'public.course_reviews', 'select') then raise exception 'anon can read reviews'; end if;
  if has_table_privilege('authenticated', 'public.course_reviews', 'select') then raise exception 'authenticated can read reviews'; end if;
  if has_function_privilege('authenticated', 'public.bump_course_review_uploads(uuid, date, int)', 'execute') then
    raise exception 'authenticated can bump the counter';
  end if;
  raise notice 'course_reviews: 6 checks passed';
end $$;
