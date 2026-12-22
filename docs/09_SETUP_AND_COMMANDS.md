# SIOT CONNECT 2.0 — Setup & Setup Commands

## 0. Prerequisites to install (open-source, free)

| Tool | Version | Purpose | Install (Windows) |
|---|---|---|---|
| Node.js LTS | ≥ 20 | Server & tests | `winget install OpenJS.NodeJS.LTS` |
| Flutter SDK | Stable ≥ 3.22 (Dart ≥ 3.4) | Cross-platform client | https://docs.flutter.dev/get-started/install/windows |
| Git | latest | Version control | `winget install Git.Git` |
| PostgreSQL | ≥ 14 | Production DB (Phase 7) | `winget install PostgreSQL.PostgreSQL.17` |
| VS Code | latest | IDE | `winget install Microsoft.VisualStudioCode` |

Verify:
```powershell
node --version
dart --version
flutter --version
flutter doctor
```

> **Note on this development sandbox:** Flutter/Dart, Node on PATH, and npm registry access are unavailable. A Node v22 runtime embedded with Unity was used to execute and verify the server domain core and HTTP tests. Flutter files are provided as source and must be analyzed/built after installing the Flutter SDK.

---

## 1. Project initialization (Git)

```powershell
cd "C:\Users\kadup\OneDrive\Documents\Default Project\siot_connect_2"
git init
git branch -M main
git add .
git commit -m "Phase 1: SIOT CONNECT 2.0 foundation, architecture and design system"
```
Create an empty private GitHub repository, then:
```powershell
git remote add origin https://github.com/<your-username>/siot-connect-2.0.git
git push -u origin main
```
Verify `.gitignore` excludes `.env`, `*.jwt`, `server/data/*.json` snapshots, `client/.dart_tool/`, `client/build/`, `node_modules/`.

---

## 2. Server — zero-dependency dev mode (works immediately)

```powershell
cd siot_connect_2\server
node --version            # Node 20+ required
node src/http/server.js   # starts zero-dep dev HTTP adapter on :3000
```
Test in another terminal:
```powershell
Invoke-RestMethod http://localhost:3000/health
Invoke-RestMethod http://localhost:3000/api/v1/meta
```
Run the test suite:
```powershell
node --test test/*.test.js
```

## 3. Server — Express production adapter (after `npm install`)

```powershell
cd siot_connect_2\server
npm install
Copy-Item .env.example .env
# Edit .env: set a strong random JWT_SECRET, PORT, DATA_PROVIDER=dev
npm run start:express
```
Generate a secret:
```powershell
node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"
```

## 4. Flutter client

```powershell
cd siot_connect_2\client
flutter pub get
flutter analyze
flutter test
```
Run on a target platform:
```powershell
flutter run -d chrome              # Web
flutter run -d windows             # Windows desktop
flutter run                        # Connected Android/iOS device or emulator
flutter build apk --release        # Android APK
flutter build web --release        # Web bundle
flutter build windows --release    # Windows desktop
flutter build linux --release      # Linux desktop (on Linux)
flutter build macos --release      # macOS (on macOS)
flutter build ios --release        # iOS (on macOS)
```

Configure the API base URL per environment:
```powershell
flutter run --dart-define=SIOT_API_BASE_URL=http://10.0.2.2:3000   # Android emulator → host
flutter run -d chrome --dart-define=SIOT_API_BASE_URL=http://localhost:3000
```
Default base URL when no define is supplied: `http://localhost:3000`.

## 5. Local checks

```powershell
cd siot_connect_2
node scripts/run_all_checks.mjs
```

## 6. PostgreSQL activation (Phase 7, when credentials are supplied)

```powershell
cd siot_connect_2\server
npm install pg
# Set in .env:
# DATA_PROVIDER=postgres
# DATABASE_URL=postgresql://user:password@host:5432/siot_connect
# JWT_SECRET=<strong random secret>
npm run db:migrate
npm run start:express
```
No frontend changes required.

---

## 7. Hosting cost notes (no assumption of unlimited free hosting)

- **Development:** ₹0 software cost. Uses local machine only.
- **Minimum self-hosted production:** single Linux VPS (≈ ₹1,000–₹2,000/month), Caddy (free TLS), PostgreSQL co-located, nightly `pg_dump` backups. Domain separate (≈ ₹800/year).
- **Free tiers** (e.g. Cloudflare Pages for Flutter Web, GitHub Actions for CI) are optional and have usage caps — do not depend on them for student records without a paid backup plan.
- **Backups:** required before any real student data is stored; document restore procedure before go-live.
