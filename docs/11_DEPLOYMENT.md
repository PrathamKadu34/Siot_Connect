# SIOT CONNECT 2.0 — Deployment Guide

## 1. Production topology (self-hosted, no paid APIs)

```
Internet ── HTTPS (Caddy, free ACME TLS) ── Node/Express API (:3000)
                                              ├── PostgreSQL (:5432, localhost)
                                              └── Local uploads directory / MinIO
Flutter Web build (static files) ── Caddy ── serves /usr/share/siot/web
```

**Minimum VPS:** 2 vCPU / 4 GB RAM / 40 GB SSD (≈ ₹800–₹2,000/month).  
**Do not go live with real student records without daily `pg_dump` backups and a tested restore.**

## 2. Environment secrets

Generate strong secrets:
```bash
node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"
```

`/opt/siot/server/.env`:
```
NODE_ENV=production
PORT=3000
JWT_SECRET=<48-byte-hex-secret>
JWT_ISSUER=siot-connect
JWT_AUDIENCE=siot-connect-client
JWT_TTL_SECONDS=900
BOOTSTRAP_TOKEN=<one-time-secret-used-once-then-removed>
DATA_PROVIDER=postgres
DATABASE_URL=postgresql://siot_user:<db-password>@127.0.0.1:5432/siot_connect
```
Never commit `.env`. Remove `BOOTSTRAP_TOKEN` immediately after creating the single Principal account.

## 3. PostgreSQL activation
```bash
psql "$DATABASE_URL" -f server/src/adapters/postgres/schema.sql
npm install
npm run db:migrate
npm run start:express
```
Seed `permissions` and `role_permissions` from `shared/permissions.json` via the migration runner (Phase 7 activation step).

## 4. Caddy reverse proxy (`/etc/caddy/Caddyfile`)
```
siot.your-domain.edu {
    encode gzip
    handle /api/* {
        reverse_proxy 127.0.0.1:3000
    }
    handle /health {
        reverse_proxy 127.0.0.1:3000
    }
    handle {
        root * /usr/share/siot/web
        try_files {path} /index.html
        file_server
    }
}
```
`systemctl reload caddy` obtains and renews TLS automatically.

## 5. systemd service (`/etc/systemd/system/siot-api.service`)
```ini
[Unit]
Description=SIOT CONNECT API
After=network.target postgresql.service

[Service]
Type=simple
User=siot
WorkingDirectory=/opt/siot/server
EnvironmentFile=/opt/siot/server/.env
ExecStart=/usr/bin/node src/http/server.js --adapter=express
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```
```bash
systemctl daemon-reload && systemctl enable --now siot-api
```

## 6. Backups & restore
```bash
# Daily 02:00 cron
pg_dump "$DATABASE_URL" | gzip > /var/backups/siot/siot_$(date +%F).sql.gz
# Retain 30 days
find /var/backups/siot -name 'siot_*.sql.gz' -mtime +30 -delete
# Restore
gunzip -c /var/backups/siot/siot_YYYY-MM-DD.sql.gz | psql "$DATABASE_URL"
```
Also back up the uploads directory alongside the DB.

## 7. Client builds
```powershell
cd client
flutter pub get
flutter build web --release --dart-define=SIOT_API_BASE_URL=https://siot.your-domain.edu
flutter build apk --release --dart-define=SIOT_API_BASE_URL=https://siot.your-domain.edu
flutter build windows --release --dart-define=SIOT_API_BASE_URL=https://siot.your-domain.edu
```
Copy `client/build/web` to `/usr/share/siot/web`. iOS/macOS builds must run on macOS (`flutter build ipa`, `flutter build macos`).

## 8. Go-live security checklist
- [ ] HTTPS enforced; no plaintext HTTP for credentials or JWT.
- [ ] `BOOTSTRAP_TOKEN` removed from environment; exactly one Principal account verified.
- [ ] Five HOD accounts provisioned as `pending` and approved by Principal.
- [ ] Firewall restricts PostgreSQL to localhost.
- [ ] Rate limiting and audit log reviewed.
- [ ] Backup restore tested on a separate database.
- [ ] `DATA_PROVIDER=postgres` (never `dev` in production).
