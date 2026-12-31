-- When a student's phone last uploaded its contacts. `list` nudges only for a
-- match made after this, so a contact the student does not have (someone has
-- their number, they lack the other's) nudges once and not forever. Null means
-- never uploaded. Additive and re-runnable.
alter table public.friend_profiles add column if not exists last_match_at timestamptz;
