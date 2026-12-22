import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, can, requirePermission, scopeFor } from '../core/permissions.js';
import {
  assertPlainObject, validateRequiredString,
} from '../core/validation.js';
import {
  audit, nowIso, resolveCreateDepartment, scopedList, sortByDateDesc,
} from './helpers.js';

const TIME_RE = /^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$/;

function ownAssignments(repo, userId) {
  return repo.list('facultyAssignments', (a) => a.staffUserId === userId);
}

function requireEntity(repo, collection, id, label) {
  if (typeof id !== 'string' || !id) throw Errors.validation(`${label} is required`, [label]);
  const row = repo.findById(collection, id);
  if (!row) throw Errors.notFound(label);
  return row;
}

function requireDate(value, field) {
  if (typeof value !== 'string' || !value.trim() || Number.isNaN(Date.parse(value))) {
    throw Errors.validation(`${field} must be a valid date`, [field]);
  }
  return value.trim();
}

function requireTime(value, field) {
  if (typeof value !== 'string' || !TIME_RE.test(value.trim())) {
    throw Errors.validation(`${field} must be in HH:MM format`, [field]);
  }
  return value.trim();
}

function requireInt(value, field, min, max) {
  const number = Number(value);
  if (!Number.isInteger(number) || number < min || number > max) {
    throw Errors.validation(`${field} must be an integer between ${min} and ${max}`, [field]);
  }
  return number;
}

/** Admin/HOD use the manage permission; staff may only use the assigned-info edit permission. */
function requireCreatePermission(ctx, managePermission, staffPermission = null) {
  if (staffPermission && !can(ctx.actor.role, managePermission) && can(ctx.actor.role, staffPermission)) {
    return requirePermission(ctx.actor, staffPermission);
  }
  return requirePermission(ctx.actor, managePermission);
}

function assertDepartmentMatches(actor, entity, departmentId) {
  if (scopeFor(actor).mode !== 'global') {
    assertInScope(actor, entity);
  }
  if (entity.departmentId && entity.departmentId !== departmentId) {
    throw Errors.crossDepartment();
  }
  return entity;
}

export function listAcademicYears(ctx, repo) {
  requirePermission(ctx.actor, 'academic.subjects.view');
  return sortByDateDesc(repo.list('academicYears'), 'startDate');
}

export function createAcademicYear(ctx, repo) {
  requirePermission(ctx.actor, 'institution.academic_years.manage');
  const payload = assertPlainObject(ctx.body);
  const label = validateRequiredString(payload.label, 'label', 60);
  const startDate = requireDate(payload.startDate, 'startDate');
  const endDate = requireDate(payload.endDate, 'endDate');
  if (Date.parse(endDate) <= Date.parse(startDate)) {
    throw Errors.validation('endDate must be after startDate', ['endDate']);
  }
  const isActive = payload.isActive === true;
  repo.assertUnique('academicYears', (y) => y.label === label, 'Academic year label already exists');

  if (isActive) {
    for (const year of repo.list('academicYears', (y) => y.isActive)) {
      repo.update('academicYears', year.id, { isActive: false });
    }
  }
  const created = repo.insert('academicYears', {
    id: randomId('acy'),
    label,
    startDate,
    endDate,
    isActive,
    createdAt: nowIso(),
  });
  audit(repo, {
    action: 'ACADEMIC_YEAR_CREATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'academicYear',
    entityId: created.id,
    ipAddress: ctx.ip || null,
  });
  return created;
}

export function listSemesters(ctx, repo) {
  requirePermission(ctx.actor, 'academic.subjects.view');
  const academicYearId = ctx.query?.academicYearId || null;
  return repo.list('semesters', (s) => !academicYearId || s.academicYearId === academicYearId)
    .sort((a, b) => a.number - b.number);
}

export function createSemester(ctx, repo) {
  requirePermission(ctx.actor, 'institution.academic_years.manage');
  const payload = assertPlainObject(ctx.body);
  const academicYear = requireEntity(repo, 'academicYears', payload.academicYearId, 'Academic year');
  const number = requireInt(payload.number, 'number', 1, 10);
  repo.assertUnique(
    'semesters',
    (s) => s.academicYearId === academicYear.id && s.number === number,
    'Semester already exists for this academic year',
  );
  const created = repo.insert('semesters', {
    id: randomId('sem'),
    academicYearId: academicYear.id,
    number,
    createdAt: nowIso(),
  });
  audit(repo, {
    action: 'SEMESTER_CREATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'semester',
    entityId: created.id,
    ipAddress: ctx.ip || null,
  });
  return created;
}

export function listClasses(ctx, repo) {
  requirePermission(ctx.actor, 'academic.classes.view');
  const rows = scopedList(
    repo.list('classes'),
    ctx.actor,
    ctx.query?.departmentId || null,
    ownAssignments(repo, ctx.actor.id),
  );
  const semesterId = ctx.query?.semesterId || null;
  return rows.filter((c) => !semesterId || c.semesterId === semesterId);
}

export function createClass(ctx, repo) {
  requirePermission(ctx.actor, 'academic.classes.manage');
  const payload = assertPlainObject(ctx.body);
  const departmentId = resolveCreateDepartment(ctx.actor, payload.departmentId);
  if (!departmentId) throw Errors.validation('departmentId is required', ['departmentId']);
  const semester = requireEntity(repo, 'semesters', payload.semesterId, 'Semester');
  const name = validateRequiredString(payload.name, 'name', 80);
  const classYear = payload.classYear === undefined || payload.classYear === null
    ? Math.ceil(semester.number / 2)
    : requireInt(payload.classYear, 'classYear', 1, 10);
  repo.assertUnique(
    'classes',
    (c) => c.departmentId === departmentId && c.semesterId === semester.id && c.name === name,
    'Class already exists for this department and semester',
  );
  const created = repo.insert('classes', {
    id: randomId('cls'),
    departmentId,
    semesterId: semester.id,
    name,
    classYear,
    createdAt: nowIso(),
  });
  audit(repo, {
    action: 'CLASS_CREATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'class',
    entityId: created.id,
    ipAddress: ctx.ip || null,
  });
  return created;
}

export function listSubjects(ctx, repo) {
  requirePermission(ctx.actor, 'academic.subjects.view');
  const rows = scopedList(
    repo.list('subjects'),
    ctx.actor,
    ctx.query?.departmentId || null,
    ownAssignments(repo, ctx.actor.id),
  );
  const semesterId = ctx.query?.semesterId || null;
  return rows.filter((s) => !semesterId || s.semesterId === semesterId);
}

export function createSubject(ctx, repo) {
  requirePermission(ctx.actor, 'academic.subjects.manage');
  const payload = assertPlainObject(ctx.body);
  const departmentId = resolveCreateDepartment(ctx.actor, payload.departmentId);
  if (!departmentId) throw Errors.validation('departmentId is required', ['departmentId']);
  const semester = requireEntity(repo, 'semesters', payload.semesterId, 'Semester');
  const code = validateRequiredString(payload.code, 'code', 30).toUpperCase();
  const name = validateRequiredString(payload.name, 'name', 120);
  const credits = payload.credits === undefined || payload.credits === null
    ? 0
    : requireInt(payload.credits, 'credits', 0, 12);
  repo.assertUnique(
    'subjects',
    (s) => s.departmentId === departmentId && s.code === code,
    'Subject code already exists in this department',
  );
  const created = repo.insert('subjects', {
    id: randomId('sub'),
    departmentId,
    semesterId: semester.id,
    code,
    name,
    credits,
    createdAt: nowIso(),
  });
  audit(repo, {
    action: 'SUBJECT_CREATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'subject',
    entityId: created.id,
    ipAddress: ctx.ip || null,
  });
  return created;
}

export function listTimetables(ctx, repo) {
  requirePermission(ctx.actor, 'academic.timetable.view');
  const assignments = ownAssignments(repo, ctx.actor.id);
  let rows = scopedList(
    repo.list('timetables'),
    ctx.actor,
    ctx.query?.departmentId || null,
    assignments,
  );
  if (ctx.query?.classId) rows = rows.filter((t) => t.classId === ctx.query.classId);
  if (ctx.query?.dayOfWeek) {
    const day = requireInt(ctx.query.dayOfWeek, 'dayOfWeek', 1, 7);
    rows = rows.filter((t) => Number(t.dayOfWeek) === day);
  }

  const subjects = new Map(repo.list('subjects').map((s) => [s.id, s]));
  const users = new Map(repo.list('users').map((u) => [u.id, u]));
  const locations = new Map(repo.list('campusLocations').map((l) => [l.id, l]));

  return rows.map((row) => {
    const location = row.roomLocationId ? locations.get(row.roomLocationId) : null;
    return {
      ...row,
      subjectName: subjects.get(row.subjectId)?.name || null,
      staffName: row.staffUserId ? (users.get(row.staffUserId)?.fullName || null) : null,
      room: location ? `${location.building} ${location.roomNumber}`.trim() : (row.room || null),
    };
  }).sort((a, b) => (a.dayOfWeek - b.dayOfWeek) || String(a.startTime).localeCompare(String(b.startTime)));
}

export function createTimetable(ctx, repo) {
  requireCreatePermission(ctx, 'academic.timetable.manage', 'academic.assigned_info.edit');
  const payload = assertPlainObject(ctx.body);
  const departmentId = resolveCreateDepartment(ctx.actor, payload.departmentId);
  if (!departmentId) throw Errors.validation('departmentId is required', ['departmentId']);

  let staffUserId = payload.staffUserId || null;
  if (ctx.actor.role === ROLES.STAFF) {
    if (staffUserId && staffUserId !== ctx.actor.id) {
      throw Errors.forbidden('Staff may only create timetable entries for themselves');
    }
    staffUserId = ctx.actor.id;
  }
  if (staffUserId) {
    const staffUser = repo.findUserById(staffUserId);
    if (!staffUser || staffUser.role !== ROLES.STAFF) throw Errors.notFound('Staff user');
    assertDepartmentMatches(ctx.actor, staffUser, departmentId);
  }

  const classRow = requireEntity(repo, 'classes', payload.classId, 'Class');
  const subject = requireEntity(repo, 'subjects', payload.subjectId, 'Subject');
  const academicYear = requireEntity(repo, 'academicYears', payload.academicYearId, 'Academic year');
  assertDepartmentMatches(ctx.actor, classRow, departmentId);
  assertDepartmentMatches(ctx.actor, subject, departmentId);

  let roomLocationId = payload.roomLocationId || null;
  if (roomLocationId && !repo.findById('campusLocations', roomLocationId)) {
    throw Errors.notFound('Campus location');
  }
  const dayOfWeek = requireInt(payload.dayOfWeek, 'dayOfWeek', 1, 7);
  const startTime = requireTime(payload.startTime, 'startTime');
  const endTime = requireTime(payload.endTime, 'endTime');
  if (endTime <= startTime) throw Errors.validation('endTime must be after startTime', ['endTime']);

  const created = repo.insert('timetables', {
    id: randomId('tt'),
    departmentId,
    classId: classRow.id,
    subjectId: subject.id,
    staffUserId,
    roomLocationId,
    academicYearId: academicYear.id,
    dayOfWeek,
    startTime,
    endTime,
    createdAt: nowIso(),
  });
  audit(repo, {
    action: 'TIMETABLE_CREATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'timetable',
    entityId: created.id,
    ipAddress: ctx.ip || null,
  });
  return created;
}

export function listFacultyAssignments(ctx, repo) {
  requirePermission(ctx.actor, 'academic.subjects.view');
  return scopedList(
    repo.list('facultyAssignments'),
    ctx.actor,
    ctx.query?.departmentId || null,
    ownAssignments(repo, ctx.actor.id),
  );
}

export function createFacultyAssignment(ctx, repo) {
  requireCreatePermission(ctx, 'academic.subjects.manage', 'academic.assigned_info.edit');
  const payload = assertPlainObject(ctx.body);
  const departmentId = resolveCreateDepartment(ctx.actor, payload.departmentId);
  if (!departmentId) throw Errors.validation('departmentId is required', ['departmentId']);

  let staffUserId = payload.staffUserId || null;
  if (ctx.actor.role === ROLES.STAFF) {
    if (staffUserId && staffUserId !== ctx.actor.id) {
      throw Errors.forbidden('Staff may only create assignments for themselves');
    }
    staffUserId = ctx.actor.id;
  }
  if (!staffUserId) throw Errors.validation('staffUserId is required', ['staffUserId']);
  const staffUser = repo.findUserById(staffUserId);
  if (!staffUser || staffUser.role !== ROLES.STAFF) throw Errors.notFound('Staff user');
  assertDepartmentMatches(ctx.actor, staffUser, departmentId);

  const subject = requireEntity(repo, 'subjects', payload.subjectId, 'Subject');
  const classRow = requireEntity(repo, 'classes', payload.classId, 'Class');
  const academicYear = requireEntity(repo, 'academicYears', payload.academicYearId, 'Academic year');
  assertDepartmentMatches(ctx.actor, subject, departmentId);
  assertDepartmentMatches(ctx.actor, classRow, departmentId);

  repo.assertUnique(
    'facultyAssignments',
    (a) => a.staffUserId === staffUserId && a.subjectId === subject.id
      && a.classId === classRow.id && a.academicYearId === academicYear.id,
    'Faculty assignment already exists',
  );
  const created = repo.insert('facultyAssignments', {
    id: randomId('fa'),
    staffUserId,
    departmentId,
    subjectId: subject.id,
    classId: classRow.id,
    academicYearId: academicYear.id,
    createdAt: nowIso(),
  });
  audit(repo, {
    action: 'FACULTY_ASSIGNMENT_CREATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'facultyAssignment',
    entityId: created.id,
    ipAddress: ctx.ip || null,
  });
  return created;
}

/**
 * Admin/HOD see scoped performance records; staff see assigned subjects and
 * students see only their own records.
 */
export function listPerformance(ctx, repo) {
  const permission = can(ctx.actor.role, 'academic.performance.view')
    ? 'academic.performance.view'
    : 'dashboard.view';
  requirePermission(ctx.actor, permission);
  const assignments = ownAssignments(repo, ctx.actor.id);
  let rows = scopedList(
    repo.list('performanceRecords'),
    ctx.actor,
    ctx.query?.departmentId || null,
    assignments,
  );
  if (ctx.actor.role === ROLES.STAFF) {
    const assignedSubjects = new Set(assignments.map((a) => a.subjectId));
    rows = rows.filter((r) => assignedSubjects.has(r.subjectId));
  }
  if (ctx.query?.studentUserId) {
    rows = rows.filter((r) => r.studentUserId === ctx.query.studentUserId);
  }

  const users = new Map(repo.list('users').map((u) => [u.id, u]));
  const subjects = new Map(repo.list('subjects').map((s) => [s.id, s]));
  return sortByDateDesc(rows, 'updatedAt').map((row) => ({
    ...row,
    studentName: users.get(row.studentUserId)?.fullName || null,
    subjectName: subjects.get(row.subjectId)?.name || null,
  }));
}

/** Admin/HOD only: creates or updates one student/subject/academic-year record. */
export function upsertPerformance(ctx, repo) {
  // Admin uses the dedicated performance.manage code; HOD writes within their
  // department under the departmental academic manage permission.
  const permission = can(ctx.actor.role, 'academic.performance.manage')
    ? 'academic.performance.manage'
    : 'academic.subjects.manage';
  requirePermission(ctx.actor, permission);
  const payload = assertPlainObject(ctx.body);
  const student = repo.findUserById(payload.studentUserId);
  if (!student || student.role !== ROLES.STUDENT) throw Errors.notFound('Student');
  assertInScope(ctx.actor, student);

  const subject = requireEntity(repo, 'subjects', payload.subjectId, 'Subject');
  assertDepartmentMatches(ctx.actor, subject, student.departmentId);
  const academicYear = requireEntity(repo, 'academicYears', payload.academicYearId, 'Academic year');

  const maxMarks = Number(payload.maxMarks);
  const marks = Number(payload.marks);
  if (!Number.isFinite(maxMarks) || maxMarks <= 0) {
    throw Errors.validation('maxMarks must be a positive number', ['maxMarks']);
  }
  if (!Number.isFinite(marks) || marks < 0 || marks > maxMarks) {
    throw Errors.validation('marks must be between 0 and maxMarks', ['marks']);
  }
  const grade = validateRequiredString(payload.grade, 'grade', 10);

  const existing = repo.find(
    'performanceRecords',
    (r) => r.studentUserId === student.id
      && r.subjectId === subject.id
      && r.academicYearId === academicYear.id,
  );
  const timestamp = nowIso();
  const record = existing
    ? repo.update('performanceRecords', existing.id, { marks, maxMarks, grade, updatedAt: timestamp })
    : repo.insert('performanceRecords', {
      id: randomId('prf'),
      departmentId: student.departmentId,
      studentUserId: student.id,
      subjectId: subject.id,
      marks,
      maxMarks,
      grade,
      academicYearId: academicYear.id,
      createdAt: timestamp,
      updatedAt: timestamp,
    });
  audit(repo, {
    action: 'PERFORMANCE_UPSERTED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'performanceRecord',
    entityId: record.id,
    ipAddress: ctx.ip || null,
  });
  return record;
}
