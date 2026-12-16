-- Only for plain Postgres. Supabase already has this role and pgcrypto/gen_random_uuid.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
end $$;
