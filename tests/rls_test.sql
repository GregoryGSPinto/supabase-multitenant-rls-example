\set ON_ERROR_STOP on
-- Grants (Supabase gives these by default; plain Postgres does not).
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;

create temp table results (name text, ok boolean);
grant all on results to authenticated;

-- Run a query as a fake logged-in user; return the number of rows seen.
create function as_user(uid text, q text) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform set_config('request.jwt.claim.sub', uid, false);
  set local role authenticated;
  execute 'select count(*) from (' || q || ') s' into n;
  reset role;
  return n;
end $$;

create function check_eq(name text, got bigint, want bigint) returns void language plpgsql as $$
begin
  insert into results values (name, got = want);
  if got <> want then raise warning 'FAIL % (got %, want %)', name, got, want; end if;
end $$;

\set a_owner '00000000-0000-0000-0000-0000000a0001'
\set a_inst '00000000-0000-0000-0000-0000000a0002'
\set a_stu3 '00000000-0000-0000-0000-0000000a0003'
\set b_owner '00000000-0000-0000-0000-0000000b0001'
\set a_gym '00000000-0000-0000-0000-00000000a001'
\set b_gym '00000000-0000-0000-0000-00000000b001'

\o /dev/null
-- 1. Tenant isolation (reads)
select check_eq('A owner sees only own gym', as_user(:'a_owner', 'select 1 from gyms'), 1);
select check_eq('A owner cannot see B classes', as_user(:'a_owner', 'select 1 from classes where gym_id = ''' || :'b_gym' || ''''), 0);
select check_eq('A owner cannot see B attendance', as_user(:'a_owner', 'select 1 from attendance where gym_id = ''' || :'b_gym' || ''''), 0);
select check_eq('B owner cannot see A members', as_user(:'b_owner', 'select 1 from members where gym_id = ''' || :'a_gym' || ''''), 0);
select check_eq('B owner sees B members', as_user(:'b_owner', 'select 1 from members'), 2);
select check_eq('Unknown user sees nothing', as_user('00000000-0000-0000-0000-0000000f0001', 'select 1 from classes'), 0);
select check_eq('No user sees nothing', as_user('', 'select 1 from gyms'), 0);

-- 2. Roles inside one gym
select check_eq('Instructor sees all A attendance', as_user(:'a_inst', 'select 1 from attendance'), 2);
select check_eq('Student sees only own attendance', as_user(:'a_stu3', 'select 1 from attendance'), 1);
select check_eq('Student sees A classes', as_user(:'a_stu3', 'select 1 from classes'), 1);

-- 3. Writes: use "returning" counts via DO blocks
create function try_write(uid text, stmt text) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform set_config('request.jwt.claim.sub', uid, false);
  set local role authenticated;
  begin
    execute stmt;
    get diagnostics n = row_count;
  exception when insufficient_privilege then
    n := -1;  -- blocked by a WITH CHECK policy
  end;
  reset role;
  return n;
end $$;

select check_eq('Student cannot create class',
  try_write(:'a_stu3', format('insert into classes (gym_id,title,instructor_id) values (%L,%L,%L)', :'a_gym', 'x', :'a_stu3')), -1);
select check_eq('Instructor can create class',
  try_write(:'a_inst', format('insert into classes (gym_id,title,instructor_id) values (%L,%L,%L)', :'a_gym', 'new class', :'a_inst')), 1);
select check_eq('Instructor cannot create class in B',
  try_write(:'a_inst', format('insert into classes (gym_id,title,instructor_id) values (%L,%L,%L)', :'b_gym', 'x', :'a_inst')), -1);
select check_eq('Instructor cannot delete class (owner only)',
  try_write(:'a_inst', format('delete from classes where gym_id = %L', :'a_gym')), 0);
select check_eq('A owner cannot update B gym',
  try_write(:'a_owner', format('update gyms set name = %L where id = %L', 'hacked', :'b_gym')), 0);
select check_eq('A owner can rename A gym',
  try_write(:'a_owner', format('update gyms set name = %L where id = %L', 'Alpha Gym 2', :'a_gym')), 1);
select check_eq('A owner cannot add member to B',
  try_write(:'a_owner', format('insert into members values (%L,%L,%L)', :'b_gym', :'a_owner', 'owner')), -1);
select check_eq('Student cannot promote self',
  try_write(:'a_stu3', format('update members set role = %L where user_id = %L', 'owner', :'a_stu3')), 0);
select check_eq('Student cannot log attendance for someone else',
  try_write(:'a_stu3', format('insert into attendance (gym_id,class_id,student_id) values (%L,%L,%L)', :'a_gym', '00000000-0000-0000-0000-0000000ac001', '00000000-0000-0000-0000-0000000a0004')), -1);

\o
-- 4. Cross-tenant link: A instructor tries to log attendance on B's class (FK must block it)
create function try_fk(uid text, stmt text) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform set_config('request.jwt.claim.sub', uid, false);
  set local role authenticated;
  begin
    execute stmt; n := 1;
  exception when foreign_key_violation then n := -2;
  end;
  reset role;
  return n;
end $$;
select check_eq('Attendance cannot point to another gym class',
  try_fk(:'a_inst', format('insert into attendance (gym_id,class_id,student_id) values (%L,%L,%L)', :'a_gym', '00000000-0000-0000-0000-0000000bc001', :'a_stu3')), -2);

-- Report
select name, case when ok then 'PASS' else 'FAIL' end as result from results order by ok, name;
do $$ begin
  if exists (select 1 from results where not ok) then raise exception 'Some RLS tests failed'; end if;
end $$;
