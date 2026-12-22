import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { scopeFor } from '../core/permissions.js';

export const nowIso = () => new Date().toISOString();

export function audit(repo, entry) {
  return repo.appendAudit({
    id: randomId('aud'),
    timestamp: nowIso(),
    ...entry,
  });
}

/** Creates an in-app notification; push delivery goes through NotificationGateway. */
export function notify(repo, { userId, departmentId = null, eventType, title, body }) {
  return repo.insert('notifications', {
    id: randomId('ntf'),
    userId,
    departmentId,
    eventType,
    title,
    body,
    readAt: null,
    createdAt: nowIso(),
  });
}

export function paginate(items, query = {}) {
  const page = Math.max(1, Number.parseInt(query.page || '1', 10) || 1);
  const limit = Math.min(100, Math.max(1, Number.parseInt(query.limit || '25', 10) || 25));
  const start = (page - 1) * limit;
  return {
    items: items.slice(start, start + limit),
    page,
    limit,
    total: items.length,
    hasMore: start + limit < items.length,
  };
}

/**
 * Filters a list by the actor's immutable scope.
 * A requested department for a non-admin that differs from their own is denied.
 */
export function scopedList(rows, actor, requestedDepartmentId = null, facultyAssignments = []) {
  const scope = scopeFor(actor, facultyAssignments);
  if (requestedDepartmentId && scope.mode !== 'global' && requestedDepartmentId !== scope.departmentId) {
    throw Errors.crossDepartment();
  }
  return rows.filter((row) => {
    if (scope.mode === 'global') {
      return !requestedDepartmentId || row.departmentId === requestedDepartmentId;
    }
    if (row.departmentId !== scope.departmentId) return false;
    if (scope.mode === 'self') {
      const owner = row.studentUserId ?? row.userId;
      return !owner || owner === scope.userId;
    }
    if (scope.mode === 'assigned' && row.subjectId && row.classId) {
      return scope.facultyAssignments.some(
        (a) => a.subjectId === row.subjectId && a.classId === row.classId,
      );
    }
    return true;
  });
}

/** Resolves target department for a create operation; never trusts client input to expand scope. */
export function resolveCreateDepartment(actor, requestedDepartmentId = null) {
  const scope = scopeFor(actor);
  if (scope.mode === 'global') return requestedDepartmentId || null;
  if (requestedDepartmentId && requestedDepartmentId !== scope.departmentId) {
    throw Errors.crossDepartment();
  }
  return scope.departmentId;
}

export function sortByDateDesc(items, field = 'createdAt') {
  return [...items].sort((a, b) => String(b[field] || '').localeCompare(String(a[field] || '')));
}
