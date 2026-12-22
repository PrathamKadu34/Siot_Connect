# SIOT CONNECT 2.0 — Phased Implementation Checklist

Status legend: `[x]` implemented · `[t]` implemented with automated test coverage · `[!]` limited by local environment (documented honestly).

## PHASE 1 — Foundation
- [x] Specification analysis, risks, stack rationale (`01_ARCHITECTURE.md`)
- [x] Complete folder structure (`02_FOLDER_STRUCTURE.md`)
- [x] Navigation architecture & guards (`03_NAVIGATION.md`)
- [x] Four roles & permission matrix (`04_PERMISSION_MATRIX.md`)
- [x] Department isolation model (`05_DEPARTMENT_ISOLATION.md`)
- [x] Initial account provisioning design (`06_PROVISIONING.md`)
- [x] API & PostgreSQL integration strategy (`07_API_AND_DATABASE_STRATEGY.md`)
- [x] Setup commands & cost separation (`09_SETUP_AND_COMMANDS.md`)
- [t] Shared canonical department/permission specs + parity checker
- [t] Server zero-dependency domain core: permissions, isolation, crypto, errors, validation
- [t] Development data provider behind repository interface
- [t] Foundation HTTP API (health, meta, login/me/logout/password) with dev + Express adapters
- [x] Flutter foundation: Material 3 light/dark, responsive adaptive shell, Riverpod, GoRouter, splash/login/dashboard/profile/settings/help
- [t] Automated checks: Node core + HTTP tests, Dart static sanity, shared-spec parity
- [!] `flutter analyze` / `flutter test` — Flutter SDK absent in this environment

## PHASE 2 — Authentication & Approval Workflows
- [t] Secure one-time Principal bootstrap service + endpoint
- [x] Five pending HOD provisioning endpoint (`POST /api/v1/system/hods`)
- [x] Separate HOD/Staff/Student registration screen + server validation
- [x] Approval/rejection queue with mandatory rejection reason & notifications
- [x] Pending approval screen, account statuses, duplicate email/enrollment prevention
- [x] Session management, logout, password change/reset-ready architecture, account deactivation
- [t] Unit + integration tests for approval paths and privilege-escalation attempts

## PHASE 3 — Academic Management
- [x] Academic years, semesters, subjects, classes CRUD (Admin/HOD scoped)
- [x] Faculty-subject & faculty-class mapping
- [x] Timetable management + role-specific views
- [x] Student enrollment & academic performance records
- [x] User management screens (Admin/HOD scoped)

## PHASE 4 — Smart QR Attendance
- [t] Signed QR token generation (30/60/120 s configurable validity)
- [x] Attendance session CRUD + faculty ownership verification
- [x] Student QR scanner + 9-step server validation
- [t] Duplicate/replay prevention, audit history, admin correction with reason
- [x] Attendance dashboards, subject-wise percentage, charts & reports

## PHASE 5 — Campus Management
- [x] Notices (categories, attachments, pin, expiry, filters, notifications)
- [x] Assignments (creation, deadlines, submissions, status, feedback/marks)
- [x] Learning Hub (subject/semester resources, links, bookmarks, recent)
- [x] Interactive floor-plan campus map + department suggestions/Admin approval
- [x] Complaints (categories, optional image, status workflow, anonymous option + abuse investigation token)

## PHASE 6 — Advanced Features
- [x] In-app notification center, preferences, replaceable push gateway
- [x] Role dashboards with REAL statistics & `fl_chart` analytics (no fake analytics)
- [x] Certificate issuance, secure metadata download, verification code
- [x] Offline read cache + action sync queue with conflict-safe handling

## PHASE 7 — Integration & Testing
- [x] PostgreSQL schema with 23 entities, PKs, FKs, unique constraints, indexes
- [!] PostgreSQL provider activation — requires `DATABASE_URL` supplied later
- [x] File upload abstraction (local disk dev, MinIO-ready) with MIME/magic-byte validation
- [t] Server security test suite (RBAC, IDOR, department isolation, QR forgery, rate limits)
- [!] Cross-platform build checks — Flutter SDK / macOS host unavailable locally
- [x] CI workflow for Node checks + Flutter analyze/test

## PHASE 8 — Delivery
- [x] Comprehensive `README.md` with setup, credentials, architecture, testing and limitations
- [x] Environment configuration templates (no secrets committed)
- [x] GitHub repository preparation (`.gitignore`, `.github/workflows/checks.yml`)
- [x] Build & deployment instructions (`docs/09_SETUP_AND_COMMANDS.md`, `docs/11_DEPLOYMENT.md`)
- [x] Honest incomplete-feature report

## Environment limitations (not product omissions)
| Check | Status |
|---|---|
| Node core + HTTP workflow tests (`node --test`) | Passing |
| Shared spec parity + Dart static sanity | Passing |
| `flutter analyze`, `flutter test`, `flutter build *` | Not run locally — install Flutter SDK ≥3.22 |
| Express adapter runtime (`npm install`) | Not run locally — npm registry offline |
| PostgreSQL live queries | Not run locally — credentials not supplied |
| iOS/macOS builds | Require macOS host |
