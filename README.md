# SIOT CONNECT 2.0

**Saraswati Institute of Technology, Kharghar**  
*One Campus. One Platform. Complete Digital Management.*

A modular, cross-platform Smart Campus Management System: **Flutter** client (Android, iOS, Web, Windows, macOS, Linux), **Node.js/Express** REST API, and a **PostgreSQL-ready** repository architecture with a zero-dependency development data provider.

---

## Current status: PHASE 1 — Foundation (implemented & checked)

| Component | Status |
|---|---|
| Architecture, stack, cost separation, folder structure, navigation, permission matrix, department isolation, provisioning, API/DB strategy, phased checklist | **Done** — `docs/` |
| Canonical shared specs + parity checker | **Done** — `shared/`, `scripts/` |
| Server domain core (RBAC, department scope, scrypt, HS256 JWT, HMAC signed QR tokens, rate limiting, validation) | **Done + 27 tests passing** |
| Development data provider behind repository interface + dev/Express HTTP adapters | **Done** |
| PostgreSQL schema (23 entities + supporting tables) | **Done** — activation deferred to Phase 7 |
| Flutter foundation (Material 3 light/dark, responsive adaptive shell, Riverpod, GoRouter guards, login, role dashboard, scoped directory, profile/password change, settings, help) | **Done (source)** — `client/` |
| Flutter `flutter analyze` / `flutter test` | **Not run** — Flutter SDK is not installed in this development environment |

Phases 2–8 are **not implemented yet**; see `docs/08_PHASED_CHECKLIST.md` for the exact status of every item. No feature is claimed complete before implementation and tests.

---

## Quick start

### 1. Run all available local checks
```powershell
cd siot_connect_2
node scripts/run_all_checks.mjs
```
(If `node` is not on PATH, use any Node.js 20+ binary.)

### 2. Run the API (zero-dependency dev adapter)
```powershell
cd server
node src/http/server.js
```
Endpoints: `GET /health`, `GET /api/v1/meta`, `POST /api/v1/system/bootstrap`, `POST /api/v1/auth/login`, `GET /api/v1/auth/me`, `POST /api/v1/auth/logout`, `POST /api/v1/auth/password/change`, `GET /api/v1/users`.

To provision the single Principal account, set `BOOTSTRAP_TOKEN` and `JWT_SECRET` in `server/.env` (copy `.env.example`) and call `POST /api/v1/system/bootstrap` with `{ bootstrapToken, email, fullName, password }`. **No default credentials exist in source code.**

### 3. Run the Flutter client (after installing Flutter SDK)
```powershell
cd client
flutter pub get
flutter analyze
flutter test
flutter run -d chrome --dart-define=SIOT_API_BASE_URL=http://localhost:3000
```

Full command reference: `docs/09_SETUP_AND_COMMANDS.md`.

---

## Documentation index
1. `docs/01_ARCHITECTURE.md` — analysis, stack, layered design, dev vs production costs
2. `docs/02_FOLDER_STRUCTURE.md` — complete tree
3. `docs/03_NAVIGATION.md` — routes, guards, adaptive shell
4. `docs/04_PERMISSION_MATRIX.md` — four roles × ~65 permissions
5. `docs/05_DEPARTMENT_ISOLATION.md` — tenant model and IDOR defenses
6. `docs/06_PROVISIONING.md` — one-time Principal bootstrap & approvals
7. `docs/07_API_AND_DATABASE_STRATEGY.md` — REST contract & 23-entity PostgreSQL design
8. `docs/08_PHASED_CHECKLIST.md` — Phase 1–8 checklist
9. `docs/09_SETUP_AND_COMMANDS.md` — exact setup commands
10. `docs/10_SECURITY_AND_QA.md` — threat model & test plan

---

## Security highlights
- Exactly one Principal account via one-time bootstrap; registration cannot create Admin.
- Passwords hashed with salted `scrypt`; never stored or cached in plaintext.
- Short-lived HS256 JWT with `tokenVersion` invalidation and revocation on logout/password change.
- Department scope derived from the verified token, never from client parameters.
- HS256-signed QR tokens with server-side expiry (foundation for Phase 4).
- Rate limiting, input validation, audit log, security headers, pre-auth route gate.

## License / usage
Educational/institutional open-source project. No paid APIs, paid SDKs or proprietary infrastructure required.
