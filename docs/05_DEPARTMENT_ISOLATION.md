# SIOT CONNECT 2.0 — Department Isolation Model

Each of the five departments (`IT`, `CS`, `CE`, `ME`, `AE`) is a **logical tenant partition** inside one institution. Every account (except Principal) is pinned to exactly one department.

## 1. Tenant key
`department_id` (UUID / short code) is the mandatory isolation field on:
`users`, `subjects`, `classes`, `timetables`, `attendance_sessions`, `attendance_records`, `notices` (nullable = institution-wide), `assignments`, `assignment_submissions`, `study_materials`, `complaints`, `notifications`, `campus_locations`, `certificates`, `audit_logs`.

Institution-wide rows use `department_id = NULL` or `is_institution_wide = true` and are readable by all authenticated users.

## 2. Scope derivation (server-side, non-negotiable)

```
actor = verifyJwt(request)           # contains sub, role, departmentId, status, tokenVersion
scope = resolveScope(actor):
  admin   → { mode: 'global' }                     # can optionally pass department filter
  hod     → { mode: 'department', departmentId: actor.departmentId }
  staff   → { mode: 'assigned', departmentId: actor.departmentId,
              facultyAssignments: loadAssignments(actor.id) }
  student → { mode: 'self', departmentId: actor.departmentId, userId: actor.id }
```

**Rule:** `departmentId` on the actor comes from the signed token, which was minted from the persisted user record. Request query/body `departmentId` is only allowed as a *narrowing filter within scope* for Admin, never as an expansion.

## 3. Query enforcement

Central helper `scopeWhere(scope, alias?)` produces the SQL/predicate added to **every** repository read and write:

| Scope | Predicate |
|---|---|
| `global` | `TRUE` (optional `AND department_id = $filter`) |
| `department` | `department_id = actor.departmentId` |
| `assigned` | `department_id = actor.departmentId AND (subject_id, class_id) IN faculty_assignments` |
| `self` | `department_id = actor.departmentId AND student_id = actor.userId` |

For create operations, the entity's `department_id` is set from `scope.departmentId` (or validated against it for Admin), never trusted from the client.

## 4. IDOR defense checklist
- Every `GET /resource/:id`, `PATCH /resource/:id`, `DELETE /resource/:id` loads the entity first, then calls `assertInScope(actor, entity)` → `403` if outside scope (or `404` to avoid existence disclosure).
- File downloads verify `resourceId` scope **before** generating a signed download URL; storage paths are opaque UUIDs, not client-supplied paths.
- QR scan validates `student.departmentId === session.departmentId`, `student.classId === session.classId`, and subject eligibility.
- Notices: `department_id IS NULL` (institution-wide) OR `department_id = actor.departmentId`.
- Campus map: public facilities global; department labs editable only by HOD of that department or Admin.

## 5. Cross-department requests
A deliberate `403 CROSS_DEPARTMENT_DENIED` audit event is written when an actor references a department other than their own. Repeated attempts trigger account review alerts for Admin.

## 6. Testing
`server/test/isolation.test.js` verifies:
- HOD cannot read users, attendance, notices, assignments, complaints, or certificates from another department.
- Staff cannot access classes/subjects outside their faculty assignments.
- Student cannot see another student's attendance or submissions.
- Admin can read all five departments.
- Forged `departmentId` in request payload cannot expand scope.
