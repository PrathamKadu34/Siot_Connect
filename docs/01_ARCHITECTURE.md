# SIOT CONNECT 2.0 — Technical Architecture

**Organization:** Saraswati Institute of Technology, Kharghar  
**Mission:** One Campus. One Platform. Complete Digital Management.

---

## 1. Specification Analysis

The specification describes an institution-wide, multi-tenant-by-department platform with:

- Six target platforms from one shared codebase (Android, iOS, Web, Windows, macOS, Linux).
- Four strict roles (Admin/Principal, SubAdmin/HOD, Operator/Staff, User/Student) with **department-scoped data isolation**.
- A secure approval workflow where no user can self-assign a privileged role.
- Cryptographically signed, short-lived QR attendance sessions with server-side verification and replay protection.
- Academic, notice, assignment, learning hub, campus map, complaint, certificate, notification, and analytics modules.
- Offline read access with safe synchronization; no client-trusted attendance confirmation.
- PostgreSQL as the eventual system of record, but credentials/schema provisioning deferred.

### Key architectural risks and how they are addressed

| Risk | Mitigation |
|---|---|
| Privilege escalation via registration or client payload | Role is **never** accepted from the client for privileged roles. Only the secure bootstrap provisions Admin; approvals are server-side state transitions requiring an authorized approver in the same department (or Admin). |
| Cross-department data leakage (IDOR) | Every tenant-owned query carries `department_id` derived from the **authenticated token/session**, never from request params. Repository layer enforces scope predicates centrally. |
| QR attendance forgery / replay | HMAC-SHA256 signed tokens with `sessionId`, `exp`, `nonce`; server verifies signature, expiry, active session, faculty ownership, department/class/subject eligibility, and unique `(sessionId, studentId)` constraint. |
| Mock data leaking into production UI | All development data lives behind a `DataProvider` interface; UI depends only on repositories/domain contracts. Provider selection is configuration-driven. |
| Unbounded hosting cost | Open-source stack; PostgreSQL + self-hosted API + object storage (MinIO/local disk) alternatives; no paid push/map/AI services. Dev vs production cost is documented separately. |
| Flutter SDK unavailable during initial development | Core security/business logic is implemented in framework-agnostic JavaScript (Node 22 built-in `node:test`) and verified by automated tests; Flutter code is structured and reviewed for SDK compatibility once installed. |

---

## 2. Selected Technology Stack

### Client (single codebase, 6 platforms)

| Layer | Choice | Rationale |
|---|---|---|
| UI | **Flutter 3.x + Dart 3.x**, Material 3 | Official cross-platform target for Android, iOS, Web, Windows, macOS, Linux. |
| State | **Riverpod 2.x** (`flutter_riverpod`) | Compile-safe, testable providers, no BuildContext dependency for business state. |
| Navigation | **go_router 14.x** | Declarative routes, typed guards, adaptive shell (rail/drawer + bottom bar). |
| HTTP | `http` + repository adapters | Simple, no codegen required; swappable for `dio` later if needed. |
| Local cache | `shared_preferences` + `flutter_secure_storage` + `sqflite`/`drift` (Phase 6) | Secure session token storage; offline read cache with sync metadata. |
| Connectivity | `connectivity_plus` | Online/offline indicator; gates server-dependent actions. |
| QR | `qr_flutter` (generate), `mobile_scanner` (scan, Phase 4) | Free, actively maintained. |
| Charts | `fl_chart` (Phase 4/7) | Free, Material-friendly. |
| Icons | Material Icons (built-in) | No paid icon license. |

### Server

| Layer | Choice | Rationale |
|---|---|---|
| Runtime | **Node.js 20 LTS+** (22 used in this environment) | Free, cross-platform. |
| Framework | **Express 4.x** (production HTTP adapter) + zero-dependency `node:http` dev adapter | Express is the specified REST framework; the framework-agnostic controller core allows tests to run with **no npm install** and keeps business logic decoupled. |
| Auth | **JWT (HS256 via `node:crypto`)**, rotate-able signing secret from env | No paid auth provider; `jsonwebtoken` optionally used in Express adapter. |
| Password hashing | **scrypt** (`node:crypto`, memory-hard, salted, timing-safe compare) | Built into Node, no native build toolchain required; `argon2id`/`bcrypt` optional later. |
| Validation | Pure Dart/JS schema validators (zero-dep) + `zod` optional in Express adapter | Shared validation rules, no client-only trust. |
| Rate limiting | In-memory sliding window (dev) → Redis/IP store (prod) | Free; protects login/register/QR endpoints. |
| Database | **Repository interface → DevDataProvider (now) → PostgreSQL `pg` (later)** | Switching the provider requires no UI rewrite. Schema/migrations prepared. |
| File uploads | `FileStorage` interface → local disk (dev) → MinIO/S3-compatible self-hosted (prod) | No paid cloud storage required. |
| Push | `NotificationGateway` interface → in-app only (now) → self-hosted ntfy/UnifiedPush (later) | Replaceable, no FCM/APNs mandatory dependency. |

### Explicitly excluded (paid/proprietary)
No Firebase paid tier, no Google Maps API, no paid AI APIs, no paid push services, no proprietary login providers, no closed-source SDKs.

---

## 3. Layered Architecture

```
┌──────────────────────────────────────────────────────────────────┐
│  FLUTTER CLIENT (6 platforms)                                    │
│  Features → Riverpod Controllers → Domain Repositories (abstract)│
│            ↕                                                     │
│  Data Layer: ApiClient | OfflineCache | DevDataProvider          │
└───────────────────────────┬──────────────────────────────────────┘
                            │ HTTPS / REST + JWT
┌───────────────────────────▼──────────────────────────────────────┐
│  NODE SERVER                                                     │
│  HTTP Adapters (node:http dev | Express prod)                    │
│    → Middleware (auth, permission, dept scope, rate limit)        │
│    → Controllers (framework-agnostic)                            │
│    → Services (auth, approval, QR attendance, notices, ...)       │
│    → Domain Core (permission matrix, isolation rules, crypto)     │
│    → Repository Interface                                        │
│         ├─ DevDataProvider (in-memory + JSON snapshot)           │
│         └─ PostgresDataProvider (planned; schema in adapters/)   │
└───────────────────────────┬──────────────────────────────────────┘
                            │
┌───────────────────────────▼──────────────────────────────────────┐
│  PostgreSQL (future) + local object storage                      │
└──────────────────────────────────────────────────────────────────┘
```

### Dependency rule
Domain core has **zero** framework or database imports. Services depend on domain + repository interface. HTTP adapters depend on services. Flutter UI depends on domain/repository contracts, never on concrete data sources.

---

## 4. Development vs Production Cost Separation

| Environment | Components | Cost |
|---|---|---|
| **Local development (now)** | Flutter SDK, VS Code/Android Studio, Node.js 22, in-memory/JSON dev provider, local disk uploads | ₹0 (open-source, local hardware only) |
| **Self-hosted production (small campus)** | 1 VPS (2 vCPU / 4 GB RAM), PostgreSQL on same VPS, Caddy reverse proxy (free TLS), Nightly `pg_dump` to local/cheap object storage | ~₹800–₹2,000/month (VPS only; domain ~₹800/year) |
| **High-availability production** | 2 VPS + managed PostgreSQL + MinIO backups | Actual hosting quote required; **never assume free unlimited hosting** |
| **Optional external** | Domain name, email relay for password resets (SMTP relay or self-hosted) | Domain + SMTP provider cost (or free self-hosted relay) |

---

## 5. Platform Support Matrix

| Platform | Flutter target | Notes |
|---|---|---|
| Android | `flutter build apk` / `appbundle` | API 24+; camera permission for QR |
| iOS | `flutter build ipa` | Requires macOS + Xcode for signing |
| Web | `flutter build web` | Hosted on Caddy/Nginx; camera QR via browser API |
| Windows | `flutter build windows` | Desktop navigation rail |
| macOS | `flutter build macos` | Requires macOS |
| Linux | `flutter build linux` | Requires GTK dev headers |

Build hosts: Windows can build Android/Web/Windows; macOS is required for iOS/macOS builds; Linux can build Linux/Web/Android. CI can use free GitHub Actions minutes for Linux/Web/Android (macOS runners consume 10x minutes, so budget accordingly).

---

## 6. Non-Goals and Honest Limitations

- No real SMS/email OTP delivery in Phase 1; reset tokens are generated server-side and surfaced through the configured delivery adapter (dev: secure log/console; prod: SMTP).
- No native push notifications until a self-hosted gateway is configured; in-app notification center works offline/online via polling.
- iOS/macOS builds cannot be executed on this Windows development machine; they are supported by the codebase but must be built on macOS.
- No PostgreSQL connection is active until credentials are supplied; the repository abstraction and migrations are prepared.
