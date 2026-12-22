# SIOT CONNECT 2.0 — Folder Structure

Canonical layout for the complete project. Directories marked *(Phase N)* are created as that phase is implemented; foundation directories exist now.

```
siot_connect_2/
├── README.md
├── docs/
│   ├── 01_ARCHITECTURE.md
│   ├── 02_FOLDER_STRUCTURE.md
│   ├── 03_NAVIGATION.md
│   ├── 04_PERMISSION_MATRIX.md
│   ├── 05_DEPARTMENT_ISOLATION.md
│   ├── 06_PROVISIONING.md
│   ├── 07_API_AND_DATABASE_STRATEGY.md
│   ├── 08_PHASED_CHECKLIST.md
│   ├── 09_SETUP_AND_COMMANDS.md
│   └── 10_SECURITY_AND_QA.md
├── shared/                        # Single source of truth shared by client & server
│   ├── departments.json
│   ├── permissions.json           # Role → permission + scope matrix
│   └── api_contract.json          # Endpoint/method contract (Phase 2+)
├── scripts/
│   ├── check_shared_spec.mjs      # Verifies client/server spec parity
│   ├── validate_dart.py           # Static sanity check for Dart sources
│   └── run_all_checks.mjs         # ORchestrates all local checks
├── server/
│   ├── package.json               # Express listed; core runs with zero deps
│   ├── .env.example
│   ├── src/
│   │   ├── config/env.js
│   │   ├── core/
│   │   │   ├── departments.js
│   │   │   ├── errors.js
│   │   │   ├── permissions.js     # can(), scopeFor(), matrix from shared JSON
│   │   │   ├── validation.js
│   │   │   ├── crypto.js          # scrypt + HMAC signed QR tokens
│   │   │   └── store/
│   │   │       ├── repository.js  # Repository interface/contract
│   │   │       └── devStore.js    # Development data provider
│   │   ├── services/
│   │   │   ├── authService.js     # Login, sessions, bootstrap, approvals (Phase 1/2)
│   │   │   └── qrService.js       # QR session + scan verification (Phase 4 core)
│   │   ├── http/
│   │   │   ├── controllers/       # Framework-agnostic request handlers
│   │   │   │   ├── healthController.js
│   │   │   │   └── authController.js
│   │   │   ├── middleware/
│   │   │   │   ├── auth.js
│   │   │   │   ├── authorize.js
│   │   │   │   └── rateLimit.js
│   │   │   ├── devServer.js       # node:http adapter (zero deps, runnable now)
│   │   │   ├── expressApp.js      # Express adapter (npm install required)
│   │   │   └── server.js          # Entry point chooses adapter by env
│   │   └── adapters/
│   │       └── postgres/
│   │           ├── README.md      # Activation steps when credentials arrive
│   │           └── schema.sql     # 23 entities, PKs, FKs, unique constraints, indexes
│   └── test/
│       ├── permissions.test.js
│       ├── isolation.test.js
│       ├── crypto.test.js
│       ├── authService.test.js
│       ├── qrService.test.js
│       └── http.test.js
├── client/
│   ├── pubspec.yaml
│   ├── analysis_options.yaml
│   ├── assets/shared/             # Mirrors of shared/*.json for offline-first rules
│   │   ├── departments.json
│   │   └── permissions.json
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app.dart               # ProviderScope + MaterialApp.router
│   │   ├── core/
│   │   │   ├── constants/app_strings.dart
│   │   │   ├── theme/app_colors.dart
│   │   │   ├── theme/app_typography.dart
│   │   │   ├── theme/app_theme.dart
│   │   │   ├── responsive/breakpoints.dart
│   │   │   ├── responsive/adaptive_scaffold.dart
│   │   │   ├── errors/failures.dart
│   │   │   ├── network/api_client.dart
│   │   │   ├── storage/session_storage.dart
│   │   │   ├── storage/app_preferences.dart
│   │   │   └── connectivity/connectivity_service.dart
│   │   ├── domain/
│   │   │   ├── entities/role.dart
│   │   │   ├── entities/permission.dart
│   │   │   ├── entities/department.dart
│   │   │   ├── entities/user_account.dart
│   │   │   ├── entities/auth_session.dart
│   │   │   ├── entities/app_settings.dart
│   │   │   ├── permissions/permission_matrix.dart
│   │   │   └── repositories/repositories.dart
│   │   ├── data/
│   │   │   ├── models/*.dart       # JSON DTOs (Phase 1: auth/settings/department)
│   │   │   ├── providers/development_data_provider.dart
│   │   │   ├── providers/remote_data_provider.dart
│   │   │   ├── repositories/auth_repository.dart
│   │   │   ├── repositories/settings_repository.dart
│   │   │   └── cache/offline_cache.dart
│   │   ├── state/
│   │   │   ├── auth_controller.dart
│   │   │   ├── settings_controller.dart
│   │   │   └── connectivity_provider.dart
│   │   ├── navigation/
│   │   │   ├── app_router.dart
│   │   │   ├── route_paths.dart
│   │   │   └── navigation_items.dart
│   │   └── features/
│   │       ├── splash/splash_screen.dart
│   │       ├── auth/login_screen.dart
│   │       ├── shell/app_shell.dart
│   │       ├── dashboard/dashboard_screen.dart        # Role-aware (Phase 1: shell metrics)
│   │       ├── profile/profile_screen.dart
│   │       ├── settings/settings_screen.dart
│   │       ├── help/help_screen.dart
│   │       ├── attendance/            (Phase 4)
│   │       ├── notices/               (Phase 5)
│   │       ├── assignments/           (Phase 5)
│   │       ├── learning_hub/          (Phase 5)
│   │       ├── campus_map/            (Phase 5)
│   │       ├── complaints/            (Phase 5)
│   │       ├── notifications/         (Phase 6)
│   │       ├── academic/              (Phase 3)
│   │       ├── departments/           (Phase 2/3)
│   │       └── certificates/          (Phase 6)
│   └── test/
│       ├── permission_matrix_test.dart
│       ├── responsive_test.dart
│       └── widget_test.dart
└── .github/workflows/
    └── checks.yml                 # Runs Node core tests + Dart analyzer/tests when SDK present
```

## Naming conventions
- Dart: `lower_case_with_underscores.dart`, classes `UpperCamelCase`, private members `_leadingUnderscore`.
- JavaScript: `kebab-case.js`, named ESM exports, `camelCase` functions.
- SQL: `snake_case` tables/columns, `pk_` / `fk_` / `uq_` / `ix_` constraint prefixes.
