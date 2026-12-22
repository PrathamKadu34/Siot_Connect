# SIOT CONNECT 2.0 — Roles & Permission Matrix

Canonical machine-readable source: `shared/permissions.json`.  
Server: `server/src/core/permissions.js`. Client mirror: `client/lib/domain/permissions/permission_matrix.dart` + `client/assets/shared/permissions.json`.  
`scripts/check_shared_spec.mjs` verifies parity; a mismatch fails CI.

## 1. Roles

| API Role | UI Name | Scope Level | Department Assignment | Provisioning |
|---|---|---|---|---|
| `admin` | Principal / Admin | `global` | Institution-wide (`departmentId = null`) | Secure bootstrap only (exactly one) |
| `hod` | HOD / SubAdmin | `department` | Exactly one of IT, CS, CE, ME, AE | Provisioned during setup as `pending`, approved by Principal |
| `staff` | Staff / Operator | `assigned` | Exactly one department + faculty-subject/class mappings | Registration → HOD approval |
| `student` | Student / User | `self` | Exactly one department + class/semester/academic year | Registration → HOD or authorized staff approval |

## 2. Permission groups (✓ = granted)

### 2.1 Administration & governance

| Permission | Admin | HOD | Staff | Student |
|---|:---:|:---:|:---:|:---:|
| `dashboard.view` | ✓ | ✓ | ✓ | ✓ |
| `profile.manage.self` | ✓ | ✓ | ✓ | ✓ |
| `password.change.self` | ✓ | ✓ | ✓ | ✓ |
| `institution.settings.view` / `.manage` | ✓ | — | — | — |
| `institution.analytics.view` | ✓ | — | — | — |
| `institution.audit.view` | ✓ | — | — | — |
| `institution.permissions.manage` | ✓ | — | — | — |
| `institution.activity.monitor` | ✓ | — | — | — |
| `institution.academic_years.manage` | ✓ | — | — | — |
| `departments.manage` | ✓ | — | — | — |

### 2.2 Accounts & approvals

| Permission | Admin | HOD | Staff | Student |
|---|:---:|:---:|:---:|:---:|
| `users.view.all` | ✓ | — | — | — |
| `users.view.department` | ✓ | ✓ | ✓ | — |
| `users.manage.all` | ✓ | — | — | — |
| `users.manage.department` | ✓ | ✓ | — | — |
| `users.approve.hod` | ✓ | — | — | — |
| `users.approve.staff` | ✓ | ✓ | — | — |
| `users.approve.student` | ✓ | ✓ | ✓ | — |
| `users.suspend` | ✓ | — | — | — |

### 2.3 Academic structure

| Permission | Admin | HOD | Staff | Student |
|---|:---:|:---:|:---:|:---:|
| `academic.subjects.view` / `.manage` | ✓ / ✓ | ✓ / ✓ | ✓ / — | ✓ / — |
| `academic.classes.view` / `.manage` | ✓ / ✓ | ✓ / ✓ | ✓ / — | — / — |
| `academic.timetable.view` / `.manage` | ✓ / ✓ | ✓ / ✓ | ✓ / — | ✓ / — |
| `academic.schedule.view` | — | ✓ | ✓ | ✓ |
| `academic.assigned_info.edit` | — | — | ✓ | — |
| `academic.performance.view` / `.manage` | ✓ / ✓ | ✓ / — | — / — | — / — |

### 2.4 QR Attendance

| Permission | Admin | HOD | Staff | Student |
|---|:---:|:---:|:---:|:---:|
| `attendance.session.create` (institution-wide) | ✓ | — | — | — |
| `attendance.session.create.assigned` | — | — | ✓ | — |
| `attendance.session.manage.all` | ✓ | — | — | — |
| `attendance.qr.generate` | ✓ | ✓ | ✓ | — |
| `attendance.qr.scan` | — | — | — | ✓ |
| `attendance.view.all` | ✓ | — | — | — |
| `attendance.view.department` | — | ✓ | — | — |
| `attendance.view.assigned` | — | — | ✓ | — |
| `attendance.view.own` | — | — | — | ✓ |
| `attendance.correct` (reason + audit mandatory) | ✓ | — | — | — |
| `attendance.reports.generate` | ✓ | ✓ | ✓ | — |

### 2.5 Notices, assignments, learning hub

| Permission | Admin | HOD | Staff | Student |
|---|:---:|:---:|:---:|:---:|
| `notices.create.institution` / `.manage.institution` | ✓ / ✓ | — / — | — / — | — / — |
| `notices.create.department` / `.manage.department` | — / — | ✓ / ✓ | ✓ / — | — / — |
| `notices.view` | ✓ | ✓ | ✓ | ✓ |
| `assignments.create` / `.manage` | ✓ | ✓ | ✓ | — |
| `assignments.view` / `.submit` | ✓ / — | ✓ / — | ✓ / — | ✓ / ✓ |
| `assignments.submissions.view` / `.grade` | ✓ | ✓ | ✓ | — |
| `learning.upload` / `.manage` | ✓ / ✓ | ✓ / ✓ | ✓ / — | — / — |
| `learning.view` / `.bookmark` | ✓ / — | ✓ / — | ✓ / — | ✓ / ✓ |

### 2.6 Map, complaints, certificates, notifications

| Permission | Admin | HOD | Staff | Student |
|---|:---:|:---:|:---:|:---:|
| `map.view` | ✓ | ✓ | ✓ | ✓ |
| `map.manage.institution` | ✓ | — | — | — |
| `map.suggest.department` / `.edit.department` | — / — | ✓ / ✓ | ✓ / — | — / — |
| `complaints.submit` / `.view.own` | — / — | — / — | — / — | ✓ / ✓ |
| `complaints.view.department` / `.manage.department` | — / — | ✓ / ✓ | ✓ / — | — / — |
| `complaints.view.all` / `.manage.all` | ✓ / ✓ | — / — | — / — | — / — |
| `complaints.respond` | ✓ | ✓ | ✓ | — |
| `certificates.issue` | ✓ | — | — | — |
| `certificates.view.all` / `.department` / `.own` | ✓ / — / — | — / ✓ / — | — / — / — | — / — / ✓ |
| `notifications.view` / `.preferences.manage` | ✓ | ✓ | ✓ | ✓ |
| `notifications.broadcast.institution` | ✓ | — | — | — |
| `notifications.broadcast.department` | — | ✓ | — | — |

## 3. Enforcement rules

1. `can(role, permission)` returns true only if the exact code appears in that role's set in `shared/permissions.json`.
2. Scope is enforced **in addition to** permission: e.g. `hod` with `users.view.department` may only read users where `departmentId === actor.departmentId`.
3. A `staff` member with `attendance.view.assigned` may only read attendance for sessions matching their `facultyAssignments` (subject/class pairs) in their own department.
4. `student` may never write attendance records, grades, notices, or another student's data.
5. Role or department fields in a request body are **ignored** on all protected endpoints; role changes only occur through approval/bootstrap services.
6. Admin override: Principal may access any department without changing their own `departmentId = null`; override actions are audit-logged.
