# SIOT CONNECT 2.0 — API & Database Integration Strategy

## 1. Repository abstraction (no UI rewrite on DB switch)

```
Flutter UI → AuthRepository (abstract) ─┬─ RemoteAuthRepository (HTTP/JWT)  ← default
                                        └─ DevAuthRepository (dev provider) ← local fallback
Node Services → DataRepository (abstract) ─┬─ DevDataProvider (in-memory + JSON snapshot)
                                            └─ PostgresDataProvider (activated when DB ready)
```

Switching to PostgreSQL changes **only** the server's `DATA_PROVIDER=postgres` environment variable and connection settings. API paths, payloads, permission checks, and Flutter code remain unchanged.

## 2. REST API conventions

- Base path: `/api/v1`
- JSON only; `Content-Type: application/json`
- Auth: `Authorization: Bearer <jwt>`
- Errors: `{ "error": { "code": "FORBIDDEN", "message": "...", "details": [...] } }`
- Success: `{ "data": ... , "meta": { "requestId", "timestamp" } }`
- Pagination: `?page=1&limit=25&sort=created_at:desc`
- Department isolation: enforced server-side from token (Section 05).
- Rate limits: `/auth/login` 10 req / 15 min / IP; `/auth/register` 5 req / hour / IP; `/attendance/scan` 60 req / min / user.

### Planned endpoint surface (Phase 1 endpoints marked ✓, rest incremental)

| Area | Endpoints |
|---|---|
| System ✓ | `GET /health`, `GET /api/v1/meta` (departments, version) |
| Auth ✓ (foundation) | `POST /api/v1/auth/login`, `POST /api/v1/auth/logout`, `GET /api/v1/auth/me` |
| Auth (Phase 2) | `POST /api/v1/auth/register/{hod,staff,student}`, `POST /api/v1/auth/refresh`, `POST /api/v1/auth/password/change`, `POST /api/v1/auth/password/forgot`, `POST /api/v1/auth/password/reset`, `GET/POST /api/v1/approvals` |
| Admin (Phase 2) | `POST /api/v1/system/bootstrap`, `GET /api/v1/audit-logs`, `PATCH /api/v1/users/:id/status` |
| Academic (Phase 3) | CRUD `/api/v1/departments`, `/subjects`, `/classes`, `/academic-years`, `/semesters`, `/timetables`, `/faculty-assignments` |
| Attendance (Phase 4) | `POST /api/v1/attendance/sessions`, `GET /api/v1/attendance/sessions/:id/qr`, `POST /api/v1/attendance/scan`, `GET /api/v1/attendance/records`, `PATCH /api/v1/attendance/records/:id` |
| Notices (Phase 5) | CRUD `/api/v1/notices`, `POST /api/v1/notices/:id/attachments` |
| Assignments (Phase 5) | CRUD `/api/v1/assignments`, `POST /api/v1/assignments/:id/submissions`, `PATCH /api/v1/submissions/:id/grade` |
| Learning Hub (Phase 5) | CRUD `/api/v1/materials`, `POST /api/v1/bookmarks` |
| Campus Map (Phase 5) | CRUD `/api/v1/campus-locations`, `POST /api/v1/campus-locations/:id/suggest` |
| Complaints (Phase 5) | CRUD `/api/v1/complaints`, `PATCH /api/v1/complaints/:id/status` |
| Notifications (Phase 6) | `GET /api/v1/notifications`, `PATCH /api/v1/notifications/:id/read`, `PUT /api/v1/notifications/preferences` |
| Certificates (Phase 6) | CRUD `/api/v1/certificates`, `GET /api/v1/certificates/verify/:token` |

## 3. PostgreSQL design (23 required entities)

Full DDL in `server/src/adapters/postgres/schema.sql`. Summary:

| Table | Key columns / constraints |
|---|---|
| `users` | `id PK`, `email UNIQUE`, `password_hash`, `role CHECK`, `department_id FK`, `status CHECK`, `enrollment_number`, `token_version`, `created_at` |
| `roles` | `code PK`, `label`, `scope_level`, `description` |
| `permissions` | `code PK`, `group_name`, `description` |
| `role_permissions` | `role_code FK`, `permission_code FK`, `PRIMARY KEY (role_code, permission_code)` |
| `departments` | `code PK`, `name UNIQUE`, `hod_user_id FK NULL` |
| `hods` | `user_id PK FK`, `department_id FK`, `approval_status`, `approved_by FK` |
| `staff` | `user_id PK FK`, `department_id FK`, `employee_code UNIQUE`, `approval_status`, `approved_by FK` |
| `students` | `user_id PK FK`, `department_id FK`, `enrollment_number`, `class_id FK`, `semester_id FK`, `academic_year_id FK`, `approval_status`, `UNIQUE (department_id, enrollment_number)` |
| `academic_years` | `id PK`, `label UNIQUE`, `start_date`, `end_date`, `is_active` |
| `semesters` | `id PK`, `academic_year_id FK`, `number`, `UNIQUE (academic_year_id, number)` |
| `classes` | `id PK`, `department_id FK`, `semester_id FK`, `name`, `UNIQUE (department_id, semester_id, name)` |
| `subjects` | `id PK`, `department_id FK`, `semester_id FK`, `code`, `name`, `UNIQUE (department_id, code)` |
| `faculty_assignments` | `id PK`, `staff_user_id FK`, `subject_id FK`, `class_id FK`, `UNIQUE (staff_user_id, subject_id, class_id)` |
| `timetables` | `id PK`, `department_id FK`, `class_id FK`, `day_of_week`, `start_time`, `end_time`, `subject_id FK`, `staff_user_id FK`, `room_location_id FK` |
| `attendance_sessions` | `id PK`, `department_id FK`, `subject_id FK`, `class_id FK`, `faculty_user_id FK`, `session_date`, `starts_at`, `expires_at`, `status`, `nonce`, `signed_token_hash` |
| `attendance_records` | `id PK`, `session_id FK`, `student_user_id FK`, `status CHECK`, `marked_at`, `method`, `correction_reason`, `corrected_by FK`, `UNIQUE (session_id, student_user_id)` |
| `notices` | `id PK`, `department_id FK NULL` (NULL = institution-wide), `category CHECK`, `title`, `body`, `pinned`, `published_at`, `expires_at`, `created_by FK` |
| `assignments` | `id PK`, `department_id FK`, `subject_id FK`, `class_id FK`, `title`, `description`, `due_at`, `submission_enabled`, `created_by FK` |
| `assignment_submissions` | `id PK`, `assignment_id FK`, `student_user_id FK`, `file_path`, `submitted_at`, `status CHECK`, `marks`, `feedback`, `UNIQUE (assignment_id, student_user_id)` |
| `study_materials` | `id PK`, `department_id FK NULL`, `subject_id FK NULL`, `semester_id FK NULL`, `type CHECK`, `title`, `url_or_path`, `license_note`, `created_by FK` |
| `complaints` | `id PK`, `department_id FK`, `student_user_id FK NULL` (anonymous allowed), `category CHECK`, `title`, `description`, `location`, `status CHECK`, `assigned_to FK`, `investigation_token_hash` |
| `notifications` | `id PK`, `user_id FK`, `department_id FK NULL`, `event_type`, `title`, `body`, `read_at`, `created_at` |
| `campus_locations` | `id PK`, `building`, `room_number`, `department_id FK NULL`, `floor`, `facility_type`, `description`, `approved_by FK`, `approval_status` |
| `certificates` | `id PK`, `student_user_id FK`, `department_id FK`, `title`, `issuing_authority`, `issued_at`, `document_path`, `verification_code UNIQUE` |
| `audit_logs` | `id PK`, `actor_user_id FK NULL`, `action`, `entity_type`, `entity_id`, `department_id FK NULL`, `reason`, `ip_address`, `created_at` |

Additional: `notification_preferences`, `bookmarks`, `refresh_tokens`, `system_settings`, `attachments`, `password_reset_tokens`, `bootstrap_state`.

### Indexes
`ix_users_department_status(department_id, status)`, `ix_attendance_sessions_dept_date(department_id, session_date)`, `ix_attendance_records_student(student_user_id, marked_at DESC)`, `ix_notices_scope_date(department_id, published_at DESC)`, `ix_notifications_user_read(user_id, read_at)`, `ix_audit_logs_created(created_at DESC)`.

### Migration strategy
`server/src/adapters/postgres/migrations/` will contain numbered SQL files applied by a simple runner (`schema_migrations` table). No ORM codegen required; parameterized `pg` queries with explicit tenant predicates.

## 4. Local development data provider
`DevDataProvider` implements the same repository contract in memory with optional atomic JSON snapshot (`SIOT_DEV_SNAPSHOT=path`) so restarts preserve dev state. It is selected only when `DATA_PROVIDER=dev` (default). It seeds the five departments and institutional metadata — **never accounts/passwords**.
