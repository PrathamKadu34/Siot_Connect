import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { Errors } from './errors.js';

const here = dirname(fileURLToPath(import.meta.url));
const specPath = resolve(here, '../../../shared/permissions.json');

/** Canonical role → permission specification shared with the Flutter client. */
export const PERMISSION_SPEC = JSON.parse(readFileSync(specPath, 'utf8'));
export const ROLES = Object.freeze({ ADMIN: 'admin', HOD: 'hod', STAFF: 'staff', STUDENT: 'student' });
export const SCOPE_LEVELS = Object.freeze(PERMISSION_SPEC.scopeLevels);

const rolePermissionSets = Object.fromEntries(
  Object.entries(PERMISSION_SPEC.roles).map(([role, def]) => [role, new Set(def.permissions)]),
);

export function isValidRole(role) {
  return Object.hasOwn(rolePermissionSets, role);
}

/** True only when the exact permission code exists for the role. */
export function can(role, permission) {
  return Boolean(rolePermissionSets[role]?.has(permission));
}

/** Returns the immutable data-access scope derived from an authenticated actor. */
export function scopeFor(actor, facultyAssignments = []) {
  if (!actor || !isValidRole(actor.role)) {
    throw Errors.forbidden('Unknown role');
  }
  switch (actor.role) {
    case ROLES.ADMIN:
      return { mode: 'global', departmentId: null, userId: actor.id };
    case ROLES.HOD:
      return { mode: 'department', departmentId: actor.departmentId, userId: actor.id };
    case ROLES.STAFF:
      return {
        mode: 'assigned',
        departmentId: actor.departmentId,
        userId: actor.id,
        facultyAssignments,
      };
    case ROLES.STUDENT:
      return { mode: 'self', departmentId: actor.departmentId, userId: actor.id };
    default:
      throw Errors.forbidden('Unknown role');
  }
}

/**
 * Scope predicate factory for repository queries.
 * `departmentId` from a request may only narrow an Admin scope, never expand it.
 */
export function scopeWhere(scope, requestedDepartmentId = null, alias = '') {
  const col = (name) => (alias ? `${alias}.${name}` : name);
  if (scope.mode === 'global') {
    if (requestedDepartmentId) {
      return { clause: `${col('department_id')} = ?`, params: [requestedDepartmentId] };
    }
    return { clause: '1 = 1', params: [] };
  }
  if (!scope.departmentId) {
    throw Errors.forbidden('Account is not assigned to a department');
  }
  if (requestedDepartmentId && requestedDepartmentId !== scope.departmentId) {
    throw Errors.crossDepartment();
  }
  return { clause: `${col('department_id')} = ?`, params: [scope.departmentId] };
}

/** Throws CROSS_DEPARTMENT_DENIED / FORBIDDEN when an entity is outside actor scope. */
export function assertInScope(actor, entity, facultyAssignments = []) {
  if (!entity) throw Errors.notFound();
  const scope = scopeFor(actor, facultyAssignments);

  if (scope.mode === 'global') return entity;

  if (entity.departmentId !== scope.departmentId) {
    throw Errors.crossDepartment();
  }

  if (scope.mode === 'self') {
    const ownerId = entity.studentUserId ?? entity.userId;
    if (ownerId && ownerId !== scope.userId) {
      throw Errors.forbidden('You may only access your own records');
    }
  }

  if (scope.mode === 'assigned' && entity.subjectId && entity.classId) {
    const allowed = scope.facultyAssignments.some(
      (a) => a.subjectId === entity.subjectId && a.classId === entity.classId,
    );
    if (!allowed) throw Errors.forbidden('Outside your assigned subjects and classes');
  }
  return entity;
}

/** Server-side authorization guard used by services (never trust the client). */
export function requirePermission(actor, permission) {
  if (!actor) throw Errors.unauthenticated();
  if (!can(actor.role, permission)) {
    throw Errors.forbidden(`Missing permission: ${permission}`);
  }
  return true;
}
