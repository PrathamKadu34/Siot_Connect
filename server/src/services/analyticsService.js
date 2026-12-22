import { Errors } from '../core/errors.js';
import { ROLES, requirePermission, scopeFor } from '../core/permissions.js';
import { DEPARTMENTS } from '../core/departments.js';
import { assertPlainObject } from '../core/validation.js';
import { audit, nowIso, paginate } from './helpers.js';

const OPEN_COMPLAINT_STATUSES = new Set(['submitted', 'under_review', 'assigned', 'in_progress']);
const SENSITIVE_ACTIONS = new Set([
  'SYSTEM_BOOTSTRAP_PRINCIPAL',
  'BOOTSTRAP_REJECTED',
  'ROLE_ESCALATION_ATTEMPT',
  'USER_REGISTERED',
  'USER_APPROVED',
  'USER_REJECTED',
  'USER_STATUS_CHANGED',
  'HOD_PROVISIONED',
  'NOTIFICATION_BROADCAST',
  'CERTIFICATE_ISSUED',
  'SYSTEM_SETTINGS_UPDATED',
  'PERFORMANCE_UPSERTED',
]);
const SUBMITTED_SUBMISSION_STATUSES = new Set(['pending', 'submitted', 'late']);

function sortDesc(items, keyFn) {
  return [...items].sort((a, b) => String(keyFn(b) || '').localeCompare(String(keyFn(a) || '')));
}

function sortAsc(items, keyFn) {
  return [...items].sort((a, b) => String(keyFn(a) || '').localeCompare(String(keyFn(b) || '')));
}

function percentage(part, total) {
  return total > 0 ? Math.round((part / total) * 1000) / 10 : null;
}

function attendanceRate(records) {
  if (!records.length) return null;
  const attended = records.filter((r) => r.status === 'present' || r.status === 'late').length;
  return percentage(attended, records.length);
}

function isSensitiveEvent(entry) {
  return String(entry.action || '').startsWith('AUTH_') || SENSITIVE_ACTIONS.has(entry.action);
}

/**
 * Role-aware dashboard metrics derived strictly from persisted repository state.
 * Empty collections yield 0 counts or null percentages.
 */
export function dashboardAnalytics(ctx, repo) {
  requirePermission(ctx.actor, 'dashboard.view');
  const actor = ctx.actor;
  const isAdmin = actor.role === ROLES.ADMIN;

  const users = repo.list('users');
  const sessions = repo.list('attendanceSessions');
  const attendanceRecords = repo.list('attendanceRecords');
  const complaints = repo.list('complaints');
  const notices = repo.list('notices');
  const assignments = repo.list('assignments');
  const submissions = repo.list('submissions');
  const facultyAssignments = repo.list('facultyAssignments');
  const subjects = repo.list('subjects');
  const timetables = repo.list('timetables');
  const notifications = repo.list('notifications');

  const ownAssignments = facultyAssignments.filter((a) => a.staffUserId === actor.id);
  const scope = scopeFor(actor, ownAssignments);
  const departmentId = scope.departmentId;
  const assignedSubjectIds = new Set(ownAssignments.map((a) => a.subjectId));
  const assignedClassIds = new Set(ownAssignments.map((a) => a.classId));
  const sessionById = new Map(sessions.map((s) => [s.id, s]));
  const subjectById = new Map(subjects.map((s) => [s.id, s]));

  const visibleUsers = isAdmin ? users : users.filter((u) => u.departmentId === departmentId);
  const visibleNotices = sortDesc(
    notices.filter((n) => isAdmin || !n.departmentId || n.departmentId === departmentId),
    (n) => n.publishedAt || n.createdAt,
  );
  const visibleComplaints = complaints.filter((c) => {
    if (isAdmin) return true;
    if (actor.role === ROLES.STUDENT) return c.studentUserId === actor.id;
    return c.departmentId === departmentId;
  });

  const scopedAttendance = attendanceRecords.filter((record) => {
    const session = sessionById.get(record.sessionId);
    if (actor.role === ROLES.STUDENT) return record.studentUserId === actor.id;
    if (isAdmin) return true;
    if (actor.role === ROLES.HOD) {
      return session ? session.departmentId === departmentId : record.departmentId === departmentId;
    }
    return Boolean(
      (session && (session.facultyUserId === actor.id || assignedSubjectIds.has(session.subjectId)))
      || assignedSubjectIds.has(record.subjectId),
    );
  });

  const base = {
    role: actor.role,
    scope: scope.mode,
    departmentId: departmentId || null,
    generatedAt: nowIso(),
    attendancePercentage: attendanceRate(scopedAttendance),
    openComplaints: visibleComplaints.filter((c) => OPEN_COMPLAINT_STATUSES.has(c.status)).length,
    recentNotices: visibleNotices.slice(0, 5),
    recentComplaints: sortDesc(visibleComplaints, (c) => c.updatedAt || c.createdAt).slice(0, 5),
  };

  if (isAdmin) {
    return {
      ...base,
      departments: DEPARTMENTS.length,
      totalUsers: users.length,
      activeUsers: users.filter((u) => u.status === 'active').length,
      hodCount: users.filter((u) => u.role === ROLES.HOD).length,
      staffCount: users.filter((u) => u.role === ROLES.STAFF).length,
      studentCount: users.filter((u) => u.role === ROLES.STUDENT).length,
      pendingApprovals: users.filter((u) => u.status === 'pending').length,
      totalComplaints: complaints.length,
      totalAssignments: assignments.length,
      totalNotices: notices.length,
    };
  }

  if (actor.role === ROLES.HOD) {
    return {
      ...base,
      studentCount: visibleUsers.filter((u) => u.role === ROLES.STUDENT).length,
      staffCount: visibleUsers.filter((u) => u.role === ROLES.STAFF).length,
      pendingApprovals: visibleUsers.filter((u) => u.status === 'pending').length,
      assignmentsCount: assignments.filter((a) => a.departmentId === departmentId).length,
      facultyAssignmentsCount: facultyAssignments.filter((a) => a.departmentId === departmentId).length,
      timetableEntriesCount: timetables.filter((t) => t.departmentId === departmentId).length,
    };
  }

  if (actor.role === ROLES.STAFF) {
    const now = new Date();
    const today = now.toISOString().slice(0, 10);
    const dayOfWeek = ((now.getDay() + 6) % 7) + 1; // ISO weekday, Monday = 1
    const todaySessions = sessions.filter((s) => (
      (s.sessionDate === today || Number(s.dayOfWeek) === dayOfWeek)
      && (s.facultyUserId === actor.id || assignedSubjectIds.has(s.subjectId))
    )).length;
    const assignedAssignments = assignments.filter((a) => assignedSubjectIds.has(a.subjectId));
    const assignedAssignmentIds = new Set(assignedAssignments.map((a) => a.id));
    return {
      ...base,
      assignedSubjects: assignedSubjectIds.size,
      assignedClasses: assignedClassIds.size,
      todaySessions,
      pendingAssignments: assignedAssignments.filter(
        (a) => !a.dueAt || Date.parse(a.dueAt) >= Date.now(),
      ).length,
      pendingSubmissions: submissions.filter(
        (s) => assignedAssignmentIds.has(s.assignmentId)
          && SUBMITTED_SUBMISSION_STATUSES.has(s.status),
      ).length,
    };
  }

  // Student: strictly personal attendance, assignments, notices and complaint updates.
  const studentProfile = repo.find('students', (s) => s.userId === actor.id);
  const classId = studentProfile?.classId || null;
  const subjectIds = new Set(
    scopedAttendance
      .map((r) => sessionById.get(r.sessionId)?.subjectId || r.subjectId)
      .filter(Boolean),
  );
  const subjectWiseAttendance = [...subjectIds].map((subjectId) => {
    const rows = scopedAttendance.filter(
      (r) => (sessionById.get(r.sessionId)?.subjectId || r.subjectId) === subjectId,
    );
    return {
      subjectId,
      subjectName: subjectById.get(subjectId)?.name || null,
      percentage: attendanceRate(rows),
      present: rows.filter((r) => r.status === 'present' || r.status === 'late').length,
      total: rows.length,
    };
  });
  const upcomingAssignments = sortAsc(
    assignments.filter((a) => (
      (!a.departmentId || a.departmentId === departmentId)
      && (!classId || !a.classId || a.classId === classId)
      && a.dueAt
      && Date.parse(a.dueAt) >= Date.now()
    )),
    (a) => a.dueAt,
  ).slice(0, 5);

  return {
    ...base,
    subjectWiseAttendance,
    upcomingAssignments,
    complaintUpdates: sortDesc(visibleComplaints, (c) => c.updatedAt || c.createdAt)
      .slice(0, 5)
      .map((c) => ({
        id: c.id,
        title: c.title,
        status: c.status,
        resolutionNote: c.resolutionNote || null,
        updatedAt: c.updatedAt || c.createdAt || null,
      })),
    unreadNotifications: notifications.filter((n) => n.userId === actor.id && !n.readAt).length,
  };
}

/** Admin-only paginated audit log with department and action filters. */
export function auditLogs(ctx, repo) {
  requirePermission(ctx.actor, 'institution.audit.view');
  const departmentId = ctx.query?.departmentId || null;
  const actionFilter = typeof ctx.query?.action === 'string' ? ctx.query.action.trim().toUpperCase() : '';
  let entries = repo.list('auditLogs');
  if (departmentId) entries = entries.filter((e) => e.departmentId === departmentId);
  if (actionFilter) {
    entries = entries.filter((e) => String(e.action || '').toUpperCase().includes(actionFilter));
  }
  return paginate(sortDesc(entries, (e) => e.timestamp || e.createdAt), ctx.query);
}

/** Admin-only recent authentication/sensitive events and counts by action. */
export function activityMonitor(ctx, repo) {
  requirePermission(ctx.actor, 'institution.activity.monitor');
  const entries = sortDesc(repo.list('auditLogs'), (e) => e.timestamp || e.createdAt);
  const sensitive = entries.filter(isSensitiveEvent);
  const countsByAction = {};
  for (const entry of sensitive) {
    countsByAction[entry.action] = (countsByAction[entry.action] || 0) + 1;
  }
  const limit = Math.min(100, Math.max(1, Number.parseInt(ctx.query?.limit || '25', 10) || 25));
  return {
    recentEvents: sensitive.slice(0, limit),
    countsByAction,
    totalSensitiveEvents: sensitive.length,
    totalEvents: entries.length,
  };
}

export function systemSettings(ctx, repo) {
  requirePermission(ctx.actor, 'institution.settings.view');
  const settings = Object.fromEntries(repo.list('systemSettings').map((row) => [row.key, row.value]));
  return { settings };
}

/** Admin-only key/value settings upsert with change audit. */
export function updateSystemSettings(ctx, repo) {
  requirePermission(ctx.actor, 'institution.settings.manage');
  const payload = assertPlainObject(ctx.body);
  const incoming = assertPlainObject(payload.settings);
  const timestamp = nowIso();

  for (const [key, value] of Object.entries(incoming)) {
    if (!/^[A-Za-z0-9_.-]{1,100}$/.test(key)) {
      throw Errors.validation(`Invalid setting key: ${key}`, ['settings']);
    }
    if (value === undefined) {
      throw Errors.validation(`Invalid value for setting: ${key}`, ['settings']);
    }
    try {
      JSON.stringify(value);
    } catch {
      throw Errors.validation(`Setting ${key} must be JSON-serializable`, ['settings']);
    }
    const existing = repo.find('systemSettings', (row) => row.key === key);
    if (existing) {
      repo.update('systemSettings', existing.id || existing.key, {
        value,
        updatedBy: ctx.actor.id,
        updatedAt: timestamp,
      }, existing.id ? 'id' : 'key');
    } else {
      repo.insert('systemSettings', {
        key,
        value,
        updatedBy: ctx.actor.id,
        updatedAt: timestamp,
      });
    }
  }

  audit(repo, {
    action: 'SYSTEM_SETTINGS_UPDATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'systemSettings',
    reason: Object.keys(incoming).join(', '),
    ipAddress: ctx.ip || null,
  });
  return systemSettings(ctx, repo);
}
