# SIOT CONNECT 2.0 — Security & QA Plan

## 1. Threat model & controls

| Threat | Control | Status |
|---|---|---|
| Public registration of Admin | Role ignored on registration; bootstrap requires one-time env token, single-use flag | Design + core ready (Phase 2 endpoints) |
| Self-promotion to HOD/Admin | Role comes only from persisted user record & approval state transitions | Enforced in core |
| Cross-department data access | Token-derived `departmentId` + central `scopeWhere` / `assertInScope` on all repo calls | Enforced in core + tests |
| IDOR on `/:id` routes | Load entity → assert scope → 403/404 + audit event | Enforced in service pattern |
| Plaintext password storage | `scrypt` with 16-byte random salt, N=16384, r=8, p=1, timing-safe verify | Implemented + tested |
| QR token forgery / tampering | HMAC-SHA256 over `sessionId|exp|nonce|departmentId`, timing-safe verify | Implemented + tested |
| QR expiry & replay | Server clock `exp`, session `active` check, unique `(sessionId, studentId)` DB constraint, audit log | Implemented + tested |
| Brute-force login | Sliding-window rate limiter per IP + account lockout (Phase 2) | Implemented (limiter) |
| XSS / injection | Parameterized queries, JSON encoding, no raw HTML rendering in Flutter, input validation | Enforced |
| Secret leakage | `.env.example` only; `.gitignore` excludes `.env`; no hardcoded credentials | Enforced |
| Malicious file upload | MIME + magic-byte check, size limit, UUID filenames, scope-checked download (Phase 5) | Specified |
| Session hijacking | Short TTL JWT, `tokenVersion` invalidation, secure storage on device, HTTPS only in prod | Partially implemented |
| Audit tampering | Append-only audit log entries; Admin read-only review | Schema + service pattern |

## 2. Test strategy

| Level | Tool | Scope |
|---|---|---|
| Unit (server) | `node --test` | Permission matrix, department scope, crypto, auth service, QR service |
| HTTP integration (server) | `node --test` + `node:http` | Login, 401/403, meta, rate limit, error shape |
| Unit (client) | `flutter test` | Permission mirror parity, responsive breakpoints, validators, controllers |
| Widget (client) | `flutter test` | Login validation, role dashboard, adaptive shell at 3 widths |
| E2E (Phase 7) | `flutter integration_test` + test server | All 16 required workflows in Section 21 |
| Security (Phase 7) | OWASP ASVS checklist + automated negative tests | RBAC, IDOR, QR forgery, rate limiting, upload validation |

### Required 16 test workflows (Phase 7 sign-off)
1. Login/logout 2. Registration 3. Approval workflows 4. Role-based access 5. Department isolation 6. QR generation 7. QR expiration 8. Duplicate attendance prevention 9. Attendance reports 10. Assignment submissions 11. Notice publication 12. Complaint workflows 13. File uploads 14. Notifications 15. Responsive layouts 16. Offline behaviour.

## 3. Phase 1 honest status
- Implemented & passing locally: server core security logic, dev data provider, foundation HTTP endpoints, Node unit/integration tests, shared-spec parity, Dart static sanity.
- **Not yet verified:** Flutter compilation/tests (SDK absent), Express adapter runtime (`npm install` offline), iOS/macOS builds (require macOS), PostgreSQL queries (no DB credentials).
- No feature is claimed complete before its tests pass; Phase 2+ features are explicitly listed as not started in `08_PHASED_CHECKLIST.md`.
