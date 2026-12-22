# PostgreSQL Adapter — Activation Guide (Phase 7)

Schema: `schema.sql` (23 required entities + supporting operational tables).

## Why it is not active yet
No PostgreSQL credentials or connection details have been supplied. Until then, `DATA_PROVIDER=dev` uses `DevDataProvider`, which implements the same repository contract. **No Flutter or controller changes are required to switch.**

## Activation steps (when credentials are provided)
1. Provision PostgreSQL ≥ 14 (local, VPS, or self-hosted container).
2. Set in `server/.env`:
   ```
   DATA_PROVIDER=postgres
   DATABASE_URL=postgresql://<user>:<password>@<host>:5432/siot_connect
   JWT_SECRET=<48-byte random hex>
   ```
3. Apply schema:
   ```powershell
   psql "$env:DATABASE_URL" -f server/src/adapters/postgres/schema.sql
   ```
4. Seed `permissions` and `role_permissions` from `shared/permissions.json` (migration runner `npm run db:migrate` in Phase 7).
5. Implement `PostgresDataProvider` against `server/src/core/store/repository.js` using parameterized `pg` queries and `scopeWhere()` on every read/write.
6. Run isolation and security tests against the PostgreSQL provider before enabling real student data.

## Tenant-isolation invariants enforced by the schema
- `department_id` on every tenant-owned table; `NULL` on `notices`/`study_materials`/`campus_locations`/`notifications` means institution-wide.
- `uq_single_admin` partial unique index guarantees **at most one** Principal account.
- `ck_admin_no_department` / `ck_non_admin_has_department` guarantee correct department assignment.
- `UNIQUE (session_id, student_user_id)` on `attendance_records` guarantees one attendance record per student per session (replay/duplicate protection at the database level).
- `UNIQUE (department_id, enrollment_number)` on `students` prevents duplicate enrollment numbers.
- `UNIQUE` on `users.email` prevents duplicate emails.
- `ck_anonymous_investigation` requires an investigation token hash for anonymous complaints so authorized admins can investigate abuse without exposing identity in normal views.
