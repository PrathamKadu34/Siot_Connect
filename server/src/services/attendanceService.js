import { createHash } from 'node:crypto';
import { randomId, signQrToken, verifyQrToken } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, requirePermission } from '../core/permissions.js';
import { assertPlainObject, validateRequiredString } from '../core/validation.js';
import {
  audit, nowIso, notify, paginate, resolveCreateDepartment, scopedList, sortByDateDesc,
} from './helpers.js';

const VALIDITY_OPTIONS = new Set([30, 60, 120]);
const RECORD_STATUSES = new Set(['present', 'absent', 'late', 'excused']);
const ATTENDED_STATUSES = new Set(['present', 'late']);
const LATE_WINDOW_MS = 10 * 60 * 1000;

const sha256 = (value) => createHash('sha256').update(String(value)).digest('hex');
const toEpochSeconds = (iso) => Math.floor(Date.parse(iso) / 1000);

/** Never expose the QR nonce or its hash through API responses. */
function publicSession(session) {
  const { nonce, signedTokenHash, ...safe } = session;
  return safe;
}

function facultyAssignmentsFor(repo, actor) {
  if (actor.role !== ROLES.STAFF) return [];
  return repo.list('facultyAssignments', (a) => a.staffUserId === actor.id);
}

function assertFacultyAssignment(actor, assignments, subjectId, classId, departmentId) {
  if (actor.role !== ROLES.STAFF) return;
  const allowed = assignments.some(
    (a) => a.departmentId === departmentId && a.subjectId === subjectId && a.classId === classId,
  );
  if (!allowed) throw Errors.forbidden('Outside your assigned subjects and classes');
}

function studentsInClass(repo, classId, departmentId) {
  const enrollments = repo.list(
    'students',
    (s) => s.classId === classId && s.departmentId === departmentId,
  );
  if (enrollments.length) {
    return enrollments.map((s) => s.userId || s.user_id || s.studentUserId).filter(Boolean);
  }
  const users = repo.list(
    'users',
    (u) => u.role === 'student' && u.departmentId === departmentId,
  );
  const withClass = users.filter((u) => u.classId === classId);
  return (withClass.length ? withClass : users).map((u) => u.id);
}

function studentEnrollment(repo, userId, classId, departmentId) {
  return repo.find(
    'students',
    (s) => (s.userId || s.user_id || s.studentUserId) === userId
      && s.classId === classId
      && s.departmentId === departmentId,
  );
}

function sessionPermission(actor) {
  requirePermission(actor, actor.role === ROLES.STAFF
    ? 'attendance.session.create.assigned'
    : 'attendance.session.create');
}

function viewPermission(actor) {
  const map = {
    [ROLES.ADMIN]: 'attendance.view.all',
    [ROLES.HOD]: 'attendance.view.department',
    [ROLES.STAFF]: 'attendance.view.assigned',
    [ROLES.STUDENT]: 'attendance.view.own',
  };
  return requirePermission(actor, map[actor.role] || 'attendance.view.own');
}

function scopedRecords(ctx, repo) {
  const { actor, query } = ctx;
  viewPermission(actor);
  const assignments = facultyAssignmentsFor(repo, actor);
  const sessionsById = new Map(repo.list('attendanceSessions').map((s) => [s.id, s]));
  const subjectsById = new Map(repo.list('subjects').map((s) => [s.id, s]));
  const usersById = new Map(repo.list('users').map((u) => [u.id, u]));

  let rows = repo.list('attendanceRecords').reduce((acc, record) => {
    const session = sessionsById.get(record.sessionId);
    if (!session) return acc;
    const subject = subjectsById.get(session.subjectId);
    acc.push({
      ...record,
      departmentId: session.departmentId,
      subjectId: session.subjectId,
      classId: session.classId,
      sessionDate: session.sessionDate || String(session.startsAt || '').slice(0, 10),
      subjectName: subject?.name || null,
      studentName: usersById.get(record.studentUserId)?.fullName || null,
      date: session.sessionDate || String(session.startsAt || '').slice(0, 10),
    });
    return acc;
  }, []);

  rows = scopedList(rows, actor, query?.departmentId || null, assignments);
  if (query?.sessionId) rows = rows.filter((r) => r.sessionId === query.sessionId);
  if (query?.studentUserId) {
    if (actor.role === ROLES.STUDENT && query.studentUserId !== actor.id) {
      throw Errors.forbidden('You may only access your own records');
    }
    rows = rows.filter((r) => r.studentUserId === query.studentUserId);
  }
  if (query?.status) rows = rows.filter((r) => r.status === query.status);
  if (query?.date) rows = rows.filter((r) => r.date === query.date);
  return sortByDateDesc(rows, 'markedAt');
}

function attendanceStats(records) {
  const stats = {
    totalRecords: records.length,
    presentCount: 0,
    lateCount: 0,
    absentCount: 0,
    excusedCount: 0,
    percentage: 0,
  };
  for (const record of records) {
    if (record.status === 'present') stats.presentCount += 1;
    else if (record.status === 'late') stats.lateCount += 1;
    else if (record.status === 'absent') stats.absentCount += 1;
    else if (record.status === 'excused') stats.excusedCount += 1;
  }
  const attended = stats.presentCount + stats.lateCount;
  stats.percentage = stats.totalRecords
    ? Math.round((attended / stats.totalRecords) * 10000) / 100
    : 0;
  return stats;
}

/** Creates a signed, short-lived QR attendance session. */
export function createSession(ctx, repo) {
  const { actor, body: rawBody, config, ip } = ctx;
  sessionPermission(actor);
  const body = assertPlainObject(rawBody);

  const subjectId = validateRequiredString(body.subjectId, 'subjectId', 120);
  const classId = validateRequiredString(body.classId, 'classId', 120);
  const validitySeconds = body.validitySeconds === undefined ? 60 : Number(body.validitySeconds);
  if (!VALIDITY_OPTIONS.has(validitySeconds)) {
    throw Errors.validation('validitySeconds must be 30, 60 or 120', ['validitySeconds']);
  }

  const departmentId = resolveCreateDepartment(actor, body.departmentId || null);
  const assignments = facultyAssignmentsFor(repo, actor);

  const subject = repo.findById('subjects', subjectId);
  if (!subject) throw Errors.notFound('Subject');
  assertInScope(actor, subject, assignments);
  const classRow = repo.findById('classes', classId);
  if (!classRow) throw Errors.notFound('Class');
  assertInScope(actor, classRow, assignments);

  if (subject.departmentId !== departmentId || classRow.departmentId !== departmentId) {
    throw Errors.crossDepartment();
  }
  assertFacultyAssignment(actor, assignments, subjectId, classId, departmentId);

  const sessionDate = body.date === undefined
    ? nowIso().slice(0, 10)
    : validateRequiredString(body.date, 'date', 20);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(sessionDate)) {
    throw Errors.validation('date must use YYYY-MM-DD format', ['date']);
  }
  const startTime = body.startTime === undefined
    ? nowIso().slice(11, 16)
    : validateRequiredString(body.startTime, 'startTime', 20);

  const startsAt = nowIso();
  const startsAtMs = Date.parse(startsAt);
  const expiresAtMs = startsAtMs + validitySeconds * 1000;
  const expiresAt = new Date(expiresAtMs).toISOString();
  const sessionId = randomId('ats');
  const nonce = randomId('nonce');
  const qrToken = signQrToken(
    { sessionId, expiresAt: Math.floor(expiresAtMs / 1000), departmentId, nonce },
    config.jwtSecret,
  );

  const session = repo.insert('attendanceSessions', {
    id: sessionId,
    departmentId,
    subjectId,
    classId,
    facultyUserId: actor.id,
    sessionDate,
    startTime,
    startsAt,
    expiresAt,
    expiresAtEpoch: Math.floor(expiresAtMs / 1000),
    status: 'active',
    validitySeconds,
    nonce,
    signedTokenHash: sha256(qrToken),
    createdAt: startsAt,
  });

  for (const userId of studentsInClass(repo, classId, departmentId)) {
    notify(repo, {
      userId,
      departmentId,
      eventType: 'ATTENDANCE_SESSION_STARTED',
      title: 'Attendance session started',
      body: `QR attendance is now open for ${subject.name || subject.code || 'your subject'}.`,
    });
  }

  audit(repo, {
    action: 'ATTENDANCE_SESSION_CREATED',
    actorUserId: actor.id,
    departmentId,
    entityType: 'attendanceSession',
    entityId: session.id,
    ipAddress: ip || null,
    metadata: { subjectId, classId, validitySeconds },
  });

  return { ...publicSession(session), qrToken };
}

/** Regenerates the signed QR token for an active session owned by the actor or Admin. */
export function getSessionQr(ctx, repo) {
  const { actor, params, config } = ctx;
  requirePermission(actor, 'attendance.qr.generate');

  const session = repo.findById('attendanceSessions', params?.id);
  if (!session) throw Errors.notFound('Attendance session');

  const assignments = facultyAssignmentsFor(repo, actor);
  assertInScope(actor, session, assignments);
  if (actor.role !== ROLES.ADMIN && session.facultyUserId !== actor.id) {
    throw Errors.forbidden('Only the faculty who created this session may view its QR');
  }
  const expiresAtEpoch = session.expiresAtEpoch ?? toEpochSeconds(session.expiresAt);
  if (session.status !== 'active' || Date.parse(session.expiresAt) <= Date.now()
    || expiresAtEpoch <= Math.floor(Date.now() / 1000)) {
    throw Errors.qrExpired();
  }

  const qrToken = signQrToken(
    {
      sessionId: session.id,
      expiresAt: expiresAtEpoch,
      departmentId: session.departmentId,
      nonce: session.nonce,
    },
    config.jwtSecret,
  );
  return { session: publicSession(session), qrToken };
}

/** Lists attendance sessions visible within the actor's scope. */
export function listSessions(ctx, repo) {
  const { actor, query } = ctx;
  viewPermission(actor);
  const assignments = facultyAssignmentsFor(repo, actor);

  let rows = scopedList(repo.list('attendanceSessions'), actor, query?.departmentId || null, assignments);
  if (actor.role === ROLES.STUDENT) {
    const enrollment = repo.find(
      'students',
      (s) => (s.userId || s.user_id || s.studentUserId) === actor.id,
    ) || repo.findUserById(actor.id);
    const classId = enrollment?.classId || null;
    rows = classId ? rows.filter((s) => s.classId === classId) : [];
  }
  if (query?.subjectId) rows = rows.filter((s) => s.subjectId === query.subjectId);
  if (query?.classId) rows = rows.filter((s) => s.classId === query.classId);
  if (query?.status) rows = rows.filter((s) => s.status === query.status);

  const subjectsById = new Map(repo.list('subjects').map((s) => [s.id, s]));
  const classesById = new Map(repo.list('classes').map((c) => [c.id, c]));
  const records = repo.list('attendanceRecords');
  const enrollmentCounts = new Map();
  for (const classRow of repo.list('classes')) {
    enrollmentCounts.set(
      classRow.id,
      studentsInClass(repo, classRow.id, classRow.departmentId).length,
    );
  }

  const enriched = rows.map((session) => ({
    ...publicSession(session),
    subjectName: subjectsById.get(session.subjectId)?.name || null,
    className: classesById.get(session.classId)?.name || null,
    presentCount: records.filter(
      (r) => r.sessionId === session.id && ATTENDED_STATUSES.has(r.status),
    ).length,
    totalEligible: enrollmentCounts.get(session.classId) || 0,
  }));

  return paginate(sortByDateDesc(enriched, 'startsAt'), query);
}

/**
 * Nine-step server-side QR validation: signature, server-clock expiry, session,
 * active status, department match, class/subject eligibility, duplicate check,
 * present/late classification, and audit + notification.
 */
export function scanQr(ctx, repo) {
  const { actor, body: rawBody, config, ip } = ctx;
  requirePermission(actor, 'attendance.qr.scan');
  const body = assertPlainObject(rawBody);

  // 1. Signature & payload integrity (verifyQrToken also rejects expired tokens).
  const claims = verifyQrToken(body.qrToken, config.jwtSecret);

  // 2. Expiry checked strictly against the server clock.
  const nowMs = Date.now();
  if (claims.expiresAt <= Math.floor(nowMs / 1000)) throw Errors.qrExpired();

  // 3. Session lookup.
  const session = repo.findById('attendanceSessions', claims.sessionId);
  if (!session) throw Errors.qrInvalid();

  // 4. Active session and unexpired server-side window; bound QR to stored nonce/hash.
  if (Date.parse(session.expiresAt) <= nowMs) throw Errors.qrExpired();
  if (session.status !== 'active'
    || session.nonce !== claims.nonce
    || claims.departmentId !== session.departmentId
    || session.signedTokenHash !== sha256(body.qrToken)) {
    throw Errors.qrInvalid();
  }

  // 5. Department isolation against the token-derived department.
  if (claims.departmentId !== actor.departmentId || session.departmentId !== actor.departmentId) {
    throw Errors.crossDepartment();
  }

  // 6. Student must be enrolled in the class and eligible for the subject.
  const enrollment = studentEnrollment(repo, actor.id, session.classId, session.departmentId);
  if (!enrollment) throw Errors.forbidden('You are not enrolled in this class');
  const classRow = repo.findById('classes', session.classId);
  const subject = repo.findById('subjects', session.subjectId);
  if (!classRow || classRow.departmentId !== session.departmentId
    || !subject || subject.departmentId !== session.departmentId) {
    throw Errors.forbidden('Class or subject is not eligible for this session');
  }
  if (classRow.semesterId && subject.semesterId && classRow.semesterId !== subject.semesterId) {
    throw Errors.forbidden('Subject is not offered for this class');
  }
  if (enrollment.semesterId && subject.semesterId
    && enrollment.semesterId !== subject.semesterId) {
    throw Errors.forbidden('Subject is not offered for your semester');
  }
  if (Array.isArray(enrollment.subjectIds) && !enrollment.subjectIds.includes(session.subjectId)) {
    throw Errors.forbidden('Subject is not eligible for your enrollment');
  }

  // 7. Duplicate / replay prevention.
  const duplicate = repo.find(
    'attendanceRecords',
    (r) => r.sessionId === session.id && r.studentUserId === actor.id,
  );
  if (duplicate) throw Errors.conflict('Attendance already marked for this session');

  // 8. Present within the first 10 minutes, otherwise late.
  const status = (nowMs - Date.parse(session.startsAt)) <= LATE_WINDOW_MS ? 'present' : 'late';
  const markedAt = new Date(nowMs).toISOString();
  const record = repo.insert('attendanceRecords', {
    id: randomId('arec'),
    sessionId: session.id,
    departmentId: session.departmentId,
    studentUserId: actor.id,
    status,
    markedAt,
    method: 'qr',
    deviceId: body.deviceId || null,
    correctionReason: null,
    correctedBy: null,
    createdAt: markedAt,
  });

  // 9. Audit + notification.
  audit(repo, {
    action: 'ATTENDANCE_MARKED',
    actorUserId: actor.id,
    departmentId: session.departmentId,
    entityType: 'attendanceRecord',
    entityId: record.id,
    ipAddress: ip || null,
    metadata: { sessionId: session.id, status, deviceId: body.deviceId || null },
  });
  notify(repo, {
    userId: actor.id,
    departmentId: session.departmentId,
    eventType: 'ATTENDANCE_MARKED',
    title: 'Attendance recorded',
    body: `You were marked ${status} for ${subject.name || subject.code || 'your subject'}.`,
  });

  return {
    status,
    sessionId: session.id,
    markedAt,
    message: status === 'present' ? 'Attendance marked present' : 'Attendance marked late',
  };
}

/** Lists attendance records strictly within the actor's scope. */
export function listRecords(ctx, repo) {
  const rows = scopedRecords(ctx, repo);
  return paginate(rows, ctx.query);
}

/** Computes real subject-wise and student-wise attendance percentages. */
export function attendanceReport(ctx, repo) {
  requirePermission(ctx.actor, 'attendance.reports.generate');

  const records = scopedRecords(ctx, repo);
  const sessions = new Map(repo.list('attendanceSessions').map((s) => [s.id, s]));
  const summary = {
    ...attendanceStats(records),
    totalSessions: new Set(records.map((r) => r.sessionId)).size,
  };

  const subjectGroups = new Map();
  const studentGroups = new Map();
  for (const record of records) {
    const session = sessions.get(record.sessionId);
    const subjectKey = session?.subjectId || record.subjectId || 'unknown';
    const groups = [
      [subjectGroups, subjectKey, { subjectId: subjectKey, subjectName: record.subjectName }],
      [studentGroups, record.studentUserId, {
        studentUserId: record.studentUserId,
        studentName: record.studentName,
      }],
    ];
    for (const [map, key, base] of groups) {
      if (!map.has(key)) map.set(key, { ...base, items: [] });
      map.get(key).items.push(record);
    }
  }

  const bySubject = [...subjectGroups.values()].map(({ items, ...base }) => ({
    ...base,
    ...attendanceStats(items),
  }));
  const byStudent = [...studentGroups.values()].map(({ items, ...base }) => ({
    ...base,
    ...attendanceStats(items),
  }));

  return { summary, bySubject, byStudent, records };
}

/** Admin-only attendance correction with a mandatory reason. */
export function correctRecord(ctx, repo) {
  const { actor, body: rawBody, params, ip } = ctx;
  requirePermission(actor, 'attendance.correct');
  const body = assertPlainObject(rawBody);

  const record = repo.findById('attendanceRecords', params?.id);
  if (!record) throw Errors.notFound('Attendance record');
  assertInScope(actor, record);

  if (!RECORD_STATUSES.has(body.status)) {
    throw Errors.validation('Invalid attendance status', ['status']);
  }
  const reason = validateRequiredString(body.reason, 'reason', 500);
  if (reason.length < 5) {
    throw Errors.validation('Correction reason must be at least 5 characters', ['reason']);
  }

  const updated = repo.update('attendanceRecords', record.id, {
    status: body.status,
    method: 'correction',
    correctionReason: reason,
    correctedBy: actor.id,
    updatedAt: nowIso(),
  });

  audit(repo, {
    action: 'ATTENDANCE_CORRECTED',
    actorUserId: actor.id,
    departmentId: record.departmentId,
    entityType: 'attendanceRecord',
    entityId: record.id,
    reason,
    ipAddress: ip || null,
    metadata: { fromStatus: record.status, toStatus: body.status },
  });
  notify(repo, {
    userId: record.studentUserId,
    departmentId: record.departmentId,
    eventType: 'ATTENDANCE_CORRECTED',
    title: 'Attendance corrected',
    body: `Your attendance record was updated to ${body.status}.`,
  });

  return updated;
}
