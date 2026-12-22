-- SIOT CONNECT 2.0 — PostgreSQL schema (activation: Phase 7)
-- PostgreSQL >= 14. Uses pgcrypto gen_random_uuid() (built-in since PG 13).
-- Every tenant-owned table carries department_id as the isolation key.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Roles
CREATE TABLE IF NOT EXISTS roles (
  code          TEXT PRIMARY KEY CHECK (code IN ('admin','hod','staff','student')),
  label         TEXT NOT NULL,
  scope_level   TEXT NOT NULL CHECK (scope_level IN ('global','department','assigned','self')),
  description   TEXT
);

-- 2. Permissions
CREATE TABLE IF NOT EXISTS permissions (
  code          TEXT PRIMARY KEY,
  group_name    TEXT NOT NULL,
  description   TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS role_permissions (
  role_code       TEXT NOT NULL REFERENCES roles(code) ON DELETE CASCADE,
  permission_code TEXT NOT NULL REFERENCES permissions(code) ON DELETE CASCADE,
  PRIMARY KEY (role_code, permission_code)
);

-- 3. Departments
CREATE TABLE IF NOT EXISTS departments (
  code        TEXT PRIMARY KEY CHECK (code IN ('IT','CS','CE','ME','AE')),
  name        TEXT NOT NULL UNIQUE,
  hod_user_id UUID NULL
);

-- 4. Users (central identity; department_id derived from token on every request)
CREATE TABLE IF NOT EXISTS users (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  role               TEXT NOT NULL REFERENCES roles(code),
  department_id      TEXT NULL REFERENCES departments(code),
  email              TEXT NOT NULL UNIQUE,
  full_name          TEXT NOT NULL,
  password_hash      TEXT NOT NULL,
  status             TEXT NOT NULL DEFAULT 'pending'
                       CHECK (status IN ('pending','active','rejected','suspended','inactive')),
  rejection_reason   TEXT NULL,
  phone              TEXT NULL,
  token_version      INTEGER NOT NULL DEFAULT 1,
  last_login_at      TIMESTAMPTZ NULL,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT ck_admin_no_department CHECK (role <> 'admin' OR department_id IS NULL),
  CONSTRAINT ck_non_admin_has_department CHECK (role = 'admin' OR department_id IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS ix_users_department_status ON users (department_id, status);
CREATE UNIQUE INDEX IF NOT EXISTS uq_single_admin ON users ((1)) WHERE role = 'admin';

-- 5. Academic years
CREATE TABLE IF NOT EXISTS academic_years (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  label       TEXT NOT NULL UNIQUE,
  start_date  DATE NOT NULL,
  end_date    DATE NOT NULL,
  is_active   BOOLEAN NOT NULL DEFAULT false,
  CHECK (end_date > start_date)
);

-- 6. Semesters
CREATE TABLE IF NOT EXISTS semesters (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  academic_year_id UUID NOT NULL REFERENCES academic_years(id),
  number           SMALLINT NOT NULL CHECK (number BETWEEN 1 AND 10),
  UNIQUE (academic_year_id, number)
);

-- 7. Classes
CREATE TABLE IF NOT EXISTS classes (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id TEXT NOT NULL REFERENCES departments(code),
  semester_id   UUID NOT NULL REFERENCES semesters(id),
  name          TEXT NOT NULL,
  class_year    SMALLINT NOT NULL,
  UNIQUE (department_id, semester_id, name)
);
CREATE INDEX IF NOT EXISTS ix_classes_department ON classes (department_id);

-- 8. Subjects
CREATE TABLE IF NOT EXISTS subjects (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id TEXT NOT NULL REFERENCES departments(code),
  semester_id   UUID NOT NULL REFERENCES semesters(id),
  code          TEXT NOT NULL,
  name          TEXT NOT NULL,
  credits       SMALLINT NOT NULL DEFAULT 0,
  UNIQUE (department_id, code)
);
CREATE INDEX IF NOT EXISTS ix_subjects_department_semester ON subjects (department_id, semester_id);

-- 9. HODs
CREATE TABLE IF NOT EXISTS hods (
  user_id           UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  department_id     TEXT NOT NULL REFERENCES departments(code),
  designation       TEXT NOT NULL DEFAULT 'HOD',
  approval_status   TEXT NOT NULL DEFAULT 'pending'
                      CHECK (approval_status IN ('pending','approved','rejected')),
  approved_by       UUID NULL REFERENCES users(id),
  approved_at       TIMESTAMPTZ NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_hods_one_approved_per_department
  ON hods (department_id) WHERE approval_status = 'approved';

-- 10. Staff
CREATE TABLE IF NOT EXISTS staff (
  user_id           UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  department_id     TEXT NOT NULL REFERENCES departments(code),
  employee_code     TEXT NOT NULL UNIQUE,
  designation       TEXT NOT NULL DEFAULT 'Lecturer',
  approval_status   TEXT NOT NULL DEFAULT 'pending'
                      CHECK (approval_status IN ('pending','approved','rejected')),
  approved_by       UUID NULL REFERENCES users(id),
  approved_at       TIMESTAMPTZ NULL
);
CREATE INDEX IF NOT EXISTS ix_staff_department ON staff (department_id);

-- 11. Students
CREATE TABLE IF NOT EXISTS students (
  user_id           UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  department_id     TEXT NOT NULL REFERENCES departments(code),
  enrollment_number TEXT NOT NULL,
  class_id          UUID NOT NULL REFERENCES classes(id),
  semester_id       UUID NOT NULL REFERENCES semesters(id),
  academic_year_id  UUID NOT NULL REFERENCES academic_years(id),
  approval_status   TEXT NOT NULL DEFAULT 'pending'
                      CHECK (approval_status IN ('pending','approved','rejected')),
  approved_by       UUID NULL REFERENCES users(id),
  approved_at       TIMESTAMPTZ NULL,
  UNIQUE (department_id, enrollment_number)
);
CREATE INDEX IF NOT EXISTS ix_students_department_class ON students (department_id, class_id);

-- 12. Faculty-subject / faculty-class mapping
CREATE TABLE IF NOT EXISTS faculty_assignments (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  staff_user_id UUID NOT NULL REFERENCES staff(user_id) ON DELETE CASCADE,
  department_id TEXT NOT NULL REFERENCES departments(code),
  subject_id    UUID NOT NULL REFERENCES subjects(id),
  class_id      UUID NOT NULL REFERENCES classes(id),
  academic_year_id UUID NOT NULL REFERENCES academic_years(id),
  UNIQUE (staff_user_id, subject_id, class_id, academic_year_id)
);
CREATE INDEX IF NOT EXISTS ix_faculty_assignments_staff ON faculty_assignments (staff_user_id);

-- 13. Campus locations (before timetables, which reference rooms)
CREATE TABLE IF NOT EXISTS campus_locations (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  building          TEXT NOT NULL,
  room_number       TEXT NOT NULL,
  department_id     TEXT NULL REFERENCES departments(code),
  floor             SMALLINT NOT NULL DEFAULT 0,
  facility_type     TEXT NOT NULL
                      CHECK (facility_type IN ('classroom','laboratory','staff_room','office',
                        'library','workshop','facility')),
  description       TEXT NOT NULL DEFAULT '',
  approval_status   TEXT NOT NULL DEFAULT 'approved'
                      CHECK (approval_status IN ('pending','approved','rejected')),
  suggested_by      UUID NULL REFERENCES users(id),
  approved_by       UUID NULL REFERENCES users(id),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (building, room_number)
);
CREATE INDEX IF NOT EXISTS ix_campus_locations_department ON campus_locations (department_id);

-- 14. Timetables
CREATE TABLE IF NOT EXISTS timetables (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id    TEXT NOT NULL REFERENCES departments(code),
  class_id         UUID NOT NULL REFERENCES classes(id),
  subject_id       UUID NOT NULL REFERENCES subjects(id),
  staff_user_id    UUID NULL REFERENCES staff(user_id),
  room_location_id UUID NULL REFERENCES campus_locations(id),
  academic_year_id UUID NOT NULL REFERENCES academic_years(id),
  day_of_week      SMALLINT NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
  start_time       TIME NOT NULL,
  end_time         TIME NOT NULL,
  CHECK (end_time > start_time)
);
CREATE INDEX IF NOT EXISTS ix_timetables_class_day ON timetables (department_id, class_id, day_of_week);

-- 15. Attendance sessions
CREATE TABLE IF NOT EXISTS attendance_sessions (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id     TEXT NOT NULL REFERENCES departments(code),
  subject_id        UUID NOT NULL REFERENCES subjects(id),
  class_id          UUID NOT NULL REFERENCES classes(id),
  faculty_user_id   UUID NOT NULL REFERENCES users(id),
  session_date      DATE NOT NULL,
  starts_at         TIMESTAMPTZ NOT NULL,
  expires_at        TIMESTAMPTZ NOT NULL,
  status            TEXT NOT NULL DEFAULT 'active'
                      CHECK (status IN ('scheduled','active','expired','closed','cancelled')),
  validity_seconds  SMALLINT NOT NULL DEFAULT 60 CHECK (validity_seconds IN (30,60,120)),
  nonce             TEXT NOT NULL UNIQUE,
  signed_token_hash TEXT NOT NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (expires_at > starts_at)
);
CREATE INDEX IF NOT EXISTS ix_attendance_sessions_dept_date
  ON attendance_sessions (department_id, session_date, status);

-- 16. Attendance records (one record per student per session)
CREATE TABLE IF NOT EXISTS attendance_records (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id         UUID NOT NULL REFERENCES attendance_sessions(id) ON DELETE CASCADE,
  department_id      TEXT NOT NULL REFERENCES departments(code),
  student_user_id    UUID NOT NULL REFERENCES users(id),
  status             TEXT NOT NULL CHECK (status IN ('present','absent','late','excused')),
  marked_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  method             TEXT NOT NULL DEFAULT 'qr' CHECK (method IN ('qr','manual','correction')),
  correction_reason  TEXT NULL,
  corrected_by       UUID NULL REFERENCES users(id),
  UNIQUE (session_id, student_user_id)
);
CREATE INDEX IF NOT EXISTS ix_attendance_records_student_date
  ON attendance_records (student_user_id, marked_at DESC);

-- 17. Notices (NULL department_id = institution-wide)
CREATE TABLE IF NOT EXISTS notices (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id  TEXT NULL REFERENCES departments(code),
  category       TEXT NOT NULL CHECK (category IN ('general','academic','examination','events',
                   'holidays','department_specific','emergency')),
  title          TEXT NOT NULL,
  body           TEXT NOT NULL,
  pinned         BOOLEAN NOT NULL DEFAULT false,
  published_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at     TIMESTAMPTZ NULL,
  archived       BOOLEAN NOT NULL DEFAULT false,
  created_by     UUID NOT NULL REFERENCES users(id)
);
CREATE INDEX IF NOT EXISTS ix_notices_scope_date ON notices (department_id, published_at DESC);

-- 18. Assignments
CREATE TABLE IF NOT EXISTS assignments (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id       TEXT NOT NULL REFERENCES departments(code),
  subject_id          UUID NOT NULL REFERENCES subjects(id),
  class_id            UUID NOT NULL REFERENCES classes(id),
  title               TEXT NOT NULL,
  description         TEXT NOT NULL,
  due_at              TIMESTAMPTZ NOT NULL,
  submission_enabled  BOOLEAN NOT NULL DEFAULT true,
  created_by          UUID NOT NULL REFERENCES users(id),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_assignments_scope ON assignments (department_id, class_id, due_at);

-- 19. Assignment submissions
CREATE TABLE IF NOT EXISTS assignment_submissions (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assignment_id  UUID NOT NULL REFERENCES assignments(id) ON DELETE CASCADE,
  department_id  TEXT NOT NULL REFERENCES departments(code),
  student_user_id UUID NOT NULL REFERENCES users(id),
  file_path      TEXT NULL,
  submitted_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  status         TEXT NOT NULL DEFAULT 'submitted'
                   CHECK (status IN ('pending','submitted','late','reviewed','returned')),
  marks          NUMERIC(6,2) NULL,
  feedback       TEXT NULL,
  reviewed_by    UUID NULL REFERENCES users(id),
  reviewed_at    TIMESTAMPTZ NULL,
  UNIQUE (assignment_id, student_user_id)
);

-- 20. Study materials
CREATE TABLE IF NOT EXISTS study_materials (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id  TEXT NULL REFERENCES departments(code),
  subject_id     UUID NULL REFERENCES subjects(id),
  semester_id    UUID NULL REFERENCES semesters(id),
  type           TEXT NOT NULL CHECK (type IN ('pdf','video_link','external_link','notes',
                   'question_paper','practical','programming')),
  title          TEXT NOT NULL,
  url_or_path    TEXT NOT NULL,
  license_note   TEXT NOT NULL DEFAULT 'Institutionally authorized use only',
  created_by     UUID NOT NULL REFERENCES users(id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_materials_scope ON study_materials (department_id, subject_id);

-- 21. Complaints (anonymous option with secret investigation token hash for abuse cases)
CREATE TABLE IF NOT EXISTS complaints (
  id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id            TEXT NOT NULL REFERENCES departments(code),
  student_user_id          UUID NULL REFERENCES users(id),
  is_anonymous             BOOLEAN NOT NULL DEFAULT false,
  investigation_token_hash TEXT NULL,
  category                 TEXT NOT NULL CHECK (category IN ('lab_equipment','classroom',
                             'internet','electrical','water','cleanliness','administrative','other')),
  title                    TEXT NOT NULL,
  description              TEXT NOT NULL,
  location                 TEXT NOT NULL DEFAULT '',
  image_path               TEXT NULL,
  status                   TEXT NOT NULL DEFAULT 'submitted'
                             CHECK (status IN ('submitted','under_review','assigned',
                               'in_progress','resolved','rejected')),
  assigned_to              UUID NULL REFERENCES users(id),
  resolution_note          TEXT NULL,
  created_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT ck_anonymous_investigation CHECK (NOT is_anonymous OR investigation_token_hash IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS ix_complaints_department_status ON complaints (department_id, status);

-- 22. Notifications (in-app; push gateway replaceable)
CREATE TABLE IF NOT EXISTS notifications (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  department_id  TEXT NULL REFERENCES departments(code),
  event_type     TEXT NOT NULL,
  title          TEXT NOT NULL,
  body           TEXT NOT NULL,
  read_at        TIMESTAMPTZ NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_notifications_user_read ON notifications (user_id, read_at);

-- 23. Certificates
CREATE TABLE IF NOT EXISTS certificates (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_user_id    UUID NOT NULL REFERENCES users(id),
  department_id      TEXT NOT NULL REFERENCES departments(code),
  title              TEXT NOT NULL,
  issuing_authority  TEXT NOT NULL,
  issued_at          DATE NOT NULL,
  document_path      TEXT NOT NULL,
  verification_code  TEXT NOT NULL UNIQUE,
  issued_by          UUID NOT NULL REFERENCES users(id)
);
CREATE INDEX IF NOT EXISTS ix_certificates_student ON certificates (student_user_id);

-- Supporting operational tables
CREATE TABLE IF NOT EXISTS attachments (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id  TEXT NULL REFERENCES departments(code),
  entity_type    TEXT NOT NULL,
  entity_id      UUID NOT NULL,
  file_name      TEXT NOT NULL,
  storage_key    TEXT NOT NULL UNIQUE,
  mime_type      TEXT NOT NULL,
  size_bytes     INTEGER NOT NULL,
  uploaded_by    UUID NOT NULL REFERENCES users(id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS bookmarks (
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  material_id    UUID NOT NULL REFERENCES study_materials(id) ON DELETE CASCADE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, material_id)
);

CREATE TABLE IF NOT EXISTS refresh_tokens (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash     TEXT NOT NULL UNIQUE,
  expires_at     TIMESTAMPTZ NOT NULL,
  revoked_at     TIMESTAMPTZ NULL
);

CREATE TABLE IF NOT EXISTS password_reset_tokens (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash     TEXT NOT NULL UNIQUE,
  expires_at     TIMESTAMPTZ NOT NULL,
  used_at        TIMESTAMPTZ NULL
);

CREATE TABLE IF NOT EXISTS notification_preferences (
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  event_type     TEXT NOT NULL,
  enabled        BOOLEAN NOT NULL DEFAULT true,
  PRIMARY KEY (user_id, event_type)
);

CREATE TABLE IF NOT EXISTS system_settings (
  key            TEXT PRIMARY KEY,
  value_json     JSONB NOT NULL,
  updated_by     UUID NULL REFERENCES users(id),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS bootstrap_state (
  id             BOOLEAN PRIMARY KEY DEFAULT true CHECK (id),
  completed_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_by   UUID NOT NULL REFERENCES users(id)
);

CREATE TABLE IF NOT EXISTS audit_logs (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_user_id  UUID NULL REFERENCES users(id),
  action         TEXT NOT NULL,
  entity_type    TEXT NULL,
  entity_id      TEXT NULL,
  department_id  TEXT NULL REFERENCES departments(code),
  reason         TEXT NULL,
  ip_address     INET NULL,
  metadata_json  JSONB NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_audit_logs_created ON audit_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS ix_audit_logs_department ON audit_logs (department_id, created_at DESC);

-- Seed institutional reference data (no accounts, no credentials)
INSERT INTO roles (code, label, scope_level) VALUES
  ('admin','Principal / Admin','global'),
  ('hod','Head of Department / SubAdmin','department'),
  ('staff','Faculty / Operator','assigned'),
  ('student','Student / User','self')
ON CONFLICT (code) DO NOTHING;

INSERT INTO departments (code, name) VALUES
  ('IT','Information Technology'),
  ('CS','Computer Science'),
  ('CE','Civil Engineering'),
  ('ME','Mechanical Engineering'),
  ('AE','Automobile Engineering')
ON CONFLICT (code) DO NOTHING;
