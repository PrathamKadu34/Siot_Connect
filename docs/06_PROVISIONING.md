# SIOT CONNECT 2.0 — Initial Account Provisioning

## 1. Security principles
- **Exactly one** Principal/Admin account exists at initialization.
- **No** production credential is hardcoded in source, docs shipped with builds, or committed to Git.
- Public registration cannot create `admin`; the role field is ignored and any attempt is audit-logged.
- HOD, Staff, and Student cannot promote themselves or others to Admin/HOD.
- Bootstrap is **one-time**: a persistent `bootstrap_completed` marker in the data store prevents re-running.

## 2. Bootstrap sequence (Phase 2 production path)

```
1. Deploy server with strong random JWT_SECRET in .env (never committed).
2. Set BOOTSTRAP_TOKEN to a high-entropy one-time secret via environment/secret manager.
3. POST /api/v1/system/bootstrap  { bootstrapToken, email, fullName, password }
   - Rejects if bootstrap_completed === true                  → 409
   - Rejects if bootstrapToken !== env.BOOTSTRAP_TOKEN        → 403
   - Validates password policy (length ≥ 12, complexity, not breached common list)
   - Hashes password with scrypt + random salt
   - Creates user { role: 'admin', departmentId: null, status: 'active' }
   - Sets bootstrap_completed = true, rotates/clears BOOTSTRAP_TOKEN in memory
   - Writes CRITICAL audit entry
4. Remove BOOTSTRAP_TOKEN from environment after success.
```

For local development only, `npm run bootstrap:dev` uses a generated one-time token printed to the local console — no default password exists in code.

## 3. Five initial HOD records
Provisioned during setup by the Principal (or via a one-time setup import gated by Admin auth):
- One `hod` account per department (`IT`, `CS`, `CE`, `ME`, `AE`)
- `status: 'pending'` until the Principal approves each one
- Approval sends an in-app notification to the HOD; only after approval can they log in
- `departmentId` is immutable after provisioning except by Admin with audit reason

## 4. Registration → approval state machine

```
                submit                 approve (authorized)
[none] ───────────────▶ pending ───────────────────────────▶ active
                          │                                     │
                          │ reject (reason)                     │ suspend/deactivate
                          ▼                                     ▼
                       rejected                            suspended / inactive
                          │                                     │
                          └──────── re-apply (new request) ◀────┘ (reactivate by Admin)
```

| Applicant | Approver | Scope requirement |
|---|---|---|
| HOD | Principal (Admin) | Global |
| Staff | HOD of selected department (or Admin) | Same `departmentId` |
| Student | HOD or authorized staff of selected department (or Admin) | Same `departmentId` |

Duplicate prevention:
- Unique constraint on normalized `email`
- Unique constraint on `(departmentId, enrollmentNumber)` for students
- Unique employee code for staff (where institutionally assigned)

## 5. Session & recovery
- JWT signed HS256, short TTL (default 15 min access) + refresh token rotation (Phase 2).
- `tokenVersion` increment on password change / deactivation invalidates existing sessions.
- Password reset issues a single-use, hashed, expiring reset token delivered through `NotificationGateway` (dev: console link; prod: SMTP).
- Logout revokes active refresh token; all sessions listed in profile (Phase 2).
