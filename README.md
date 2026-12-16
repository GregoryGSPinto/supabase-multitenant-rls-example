# supabase-multitenant-rls-example

A small example of multi-tenant data isolation with Row Level Security (RLS) in Postgres / Supabase.

Each gym is a tenant. A user can have a role in a gym: `owner`, `instructor` or `student`.
The database itself blocks one gym from reading or changing another gym's data.

| Table | owner | instructor | student |
|-------|-------|-----------|---------|
| gyms | read, rename | read | read |
| members | read, add, change, remove | read | read |
| classes | read, write, delete | read, write | read |
| attendance | read all, write | read all, write | read and write only own |

All data in `supabase/seed.sql` is fake.

## How it works

- Every table has a `gym_id`.
- `role_in(gym_id)` returns the current user's role in that gym (from the JWT `sub` claim, the same way Supabase `auth.uid()` does).
- Policies use `role_in(...)`. No role in that gym means no rows.
- RLS is forced on all tables.

## Run the tests

You need `psql` and any plain Postgres (14+) where you can create a database.

```
DATABASE_URL=postgres://user:pass@localhost:5432/postgres ./run_tests.sh
```

The script makes a temporary database, applies the migration and seed, runs 19 checks
(cross-tenant reads, cross-tenant writes, role limits) and prints PASS or FAIL for each.
It drops the database at the end.

To use the migration in Supabase, copy `supabase/migrations/001_schema_and_rls.sql` into your project.
In Supabase the `authenticated` role already exists, and you can use `auth.uid()` instead of `current_user_id()`.

## Notice

This is an example for learning. It is not production code. It does not cover signup,
invitations, billing, the service role, or performance tuning. Review everything before you use it.
