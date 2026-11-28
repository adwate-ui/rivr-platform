-- A bulk read of members' full mobiles leaves a row in the audit log (#1146): export.member_phones, with how many rows, the
-- page and its size, and never a number. A page of the list (50) leaves none, nor a bulk read without mobiles. 101 Vikram is a
-- super admin, 103 Aditya an admin; a host becomes the floor here, as the seed has none (as test 600 does).
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.as_person(p_person text) returns void language sql as $$
  select set_config('role', 'authenticated', true),
         set_config('request.jwt.claims', jsonb_build_object('sub', p_person, 'role', 'authenticated')::text, true);
$$;
grant execute on function pg_temp.as_person(text) to authenticated;
update public.staff s set role = 'floor'
where s.id = (select h.id from public.staff h where h.venue_id = '00000000-0000-4000-8000-000000000001' and h.role = 'host' and h.user_id is not null
                and h.user_id <> '00000000-0000-4000-8000-000000000108' order by h.user_id limit 1);
create temp table floor_person on commit drop as
  select s.user_id::text as id from public.staff s
  where s.venue_id = '00000000-0000-4000-8000-000000000001' and s.role = 'floor' and s.user_id is not null limit 1;
create function pg_temp.reads() returns integer language sql as $$
  select count(*)::integer from public.audit_log where action = 'export.member_phones';
$$;

-- A super admin's export, a page of 1,000.
select pg_temp.as_person('00000000-0000-4000-8000-000000000101');
create temp table read_rows on commit drop as
  select count(*)::integer as n from public.members_page('00000000-0000-4000-8000-000000000001', '{"page": 1, "page_size": 1000}');
reset role;
select results_eq(
  $$ select a.actor_user_id::text, a.entity, (a.after ->> 'rows')::integer = (select n from read_rows), a.after ->> 'page_size',
            a.after::text ~ '[0-9]{10}' from public.audit_log a where a.action = 'export.member_phones' $$,
  $$ values ('00000000-0000-4000-8000-000000000101'::text, 'member'::text, true, '1000'::text, false) $$,
  'a super admin''s bulk read of mobiles is recorded: who, how many rows, the page size, and no number');

-- A page of the list, as the screen reads it, is not.
select pg_temp.as_person('00000000-0000-4000-8000-000000000101');
select ok((select count(*) > 0 from public.members_page('00000000-0000-4000-8000-000000000001', '{"page": 1, "page_size": 50}')), 'a page of 50 reads');
reset role;
select is(pg_temp.reads(), 1, 'and leaves no row');

-- An admin's export is recorded too (decision 0715); the floor's bulk read carries no mobiles, so it leaves none.
select pg_temp.as_person('00000000-0000-4000-8000-000000000103');
select ok((select count(*) > 0 from public.members_page('00000000-0000-4000-8000-000000000001', '{"page": 1, "page_size": 1000}')), 'an admin reads 1,000');
reset role;
select is(pg_temp.reads(), 2, 'which is recorded');
select pg_temp.as_person((select id from floor_person));
select ok((select count(*) > 0 from public.members_page('00000000-0000-4000-8000-000000000001', '{"page": 1, "page_size": 1000}')), 'the floor reads 1,000');
reset role;
select is(pg_temp.reads(), 2, 'with no mobiles, so nothing is recorded');

select * from finish();
rollback;
