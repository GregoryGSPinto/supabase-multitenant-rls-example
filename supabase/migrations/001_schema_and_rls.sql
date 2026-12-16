-- Example only: gyms are tenants. Fake, simplified schema.

create table gyms (
  id uuid primary key default gen_random_uuid(),
  name text not null
);

create table members (
  gym_id uuid not null references gyms(id) on delete cascade,
  user_id uuid not null,
  role text not null check (role in ('owner', 'instructor', 'student')),
  primary key (gym_id, user_id)
);

create table classes (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references gyms(id) on delete cascade,
  title text not null,
  instructor_id uuid not null,
  unique (gym_id, id)  -- lets child tables prove they point to a class of the SAME gym
);

create table attendance (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references gyms(id) on delete cascade,
  class_id uuid not null,
  student_id uuid not null,
  -- composite FK: an attendance row cannot point to a class of another gym
  foreign key (gym_id, class_id) references classes (gym_id, id) on delete cascade
);

-- Helper functions. security definer so they can read members without
-- being blocked by the members policy (which would loop).
create function current_user_id() returns uuid
language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

create function role_in(g uuid) returns text
language sql stable security definer set search_path = public, pg_temp as $$
  select role from members where gym_id = g and user_id = current_user_id()
$$;

alter table gyms enable row level security;
alter table members enable row level security;
alter table classes enable row level security;
alter table attendance enable row level security;
alter table gyms force row level security;
alter table members force row level security;
alter table classes force row level security;
alter table attendance force row level security;

-- gyms: members can see their own gym; nobody creates/deletes from the client.
create policy gyms_select on gyms for select using (role_in(id) is not null);
create policy gyms_update on gyms for update using (role_in(id) = 'owner') with check (role_in(id) = 'owner');

-- members: you see your gym's member list; only owners change it.
create policy members_select on members for select using (role_in(gym_id) is not null);
create policy members_insert on members for insert with check (role_in(gym_id) = 'owner');
create policy members_update on members for update using (role_in(gym_id) = 'owner') with check (role_in(gym_id) = 'owner');
create policy members_delete on members for delete using (role_in(gym_id) = 'owner');

-- classes: everyone in the gym reads; owner and instructor write.
create policy classes_select on classes for select using (role_in(gym_id) is not null);
create policy classes_insert on classes for insert with check (role_in(gym_id) in ('owner', 'instructor'));
create policy classes_update on classes for update using (role_in(gym_id) in ('owner', 'instructor')) with check (role_in(gym_id) in ('owner', 'instructor'));
create policy classes_delete on classes for delete using (role_in(gym_id) = 'owner');

-- attendance: staff see all; a student sees only their own rows.
create policy attendance_select on attendance for select using (
  role_in(gym_id) in ('owner', 'instructor')
  or (role_in(gym_id) = 'student' and student_id = current_user_id())
);
create policy attendance_insert on attendance for insert with check (
  role_in(gym_id) in ('owner', 'instructor')
  or (role_in(gym_id) = 'student' and student_id = current_user_id())
);
create policy attendance_delete on attendance for delete using (role_in(gym_id) in ('owner', 'instructor'));
