import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, requirePermission } from '../core/permissions.js';
import { assertPlainObject, validateRequiredString } from '../core/validation.js';
import {
  audit, nowIso, notify, paginate, resolveCreateDepartment, scopedList, sortByDateDesc,
} from './helpers.js';

const SUBMISSION_STATUSES = new Set(['reviewed', 'returned']);

function decodeBase64(value, field) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9+/=\r\n]+$/.test(value)) {
    throw Errors.validation('Invalid base64 file data', [field]);
  }
  const bytes = Buffer.from(value, 'base64');
  if (!bytes.length) throw Errors.validation('Empty file', [field]);
  return bytes;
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

function attachmentsFor(repo, entityType, entityId) {
  return repo.list('attachments', (a) => a.entityType === entityType && a.entityId === entityId);
}

function saveAttachment(ctx, repo, storage, { entityType, entityId, departmentId, body }) {
  if (!body.attachmentBase64 && !body.attachmentFileName) return null;
  if (!storage) throw Errors.validation('File storage is unavailable');
  const fileName = validateRequiredString(body.attachmentFileName, 'attachmentFileName', 180);
  const bytes = decodeBase64(body.attachmentBase64, 'attachmentBase64');
  const saved = storage.save({ fileName, mimeType: body.attachmentMimeType, bytes });
  return repo.insert('attachments', {
    id: randomId('att'),
    departmentId: departmentId ?? null,
    entityType,
    entityId,
    fileName: saved.fileName,
    storageKey: saved.key,
    mimeType: saved.mimeType,
    sizeBytes: saved.sizeBytes,
    uploadedBy: ctx.actor.id,
    createdAt: nowIso(),
  });
}

function studentsInClass(repo, classId, departmentId) {
  const enrollments = repo.list(
    'students',
    (s) => s.classId === classId && s.departmentId === departmentId,
  );
  if (enrollments.length) {
    return enrollments.map((s) => s.userId || s.user_id || s.studentUserId).filter(Boolean);
  }
  const users = repo.list('users', (u) => u.role === 'student' && u.departmentId === departmentId);
  const withClass = users.filter((u) => u.classId === classId);
  return (withClass.length ? withClass : users).map((u) => u.id);
}

function studentClassId(repo, actor) {
  const enrollment = repo.find(
    'students',
    (s) => (s.userId || s.user_id || s.studentUserId) === actor.id,
  );
  return enrollment?.classId || repo.findUserById(actor.id)?.classId || null;
}

function loadAssignmentForManage(ctx, repo) {
  const { actor, params } = ctx;
  requirePermission(actor, 'assignments.manage');
  const assignment = repo.findById('assignments', params?.id);
  if (!assignment) throw Errors.notFound('Assignment');
  const assignments = facultyAssignmentsFor(repo, actor);
  assertInScope(actor, assignment, assignments);
  assertFacultyAssignment(
    actor, assignments, assignment.subjectId, assignment.classId, assignment.departmentId,
  );
  return assignment;
}

/** Lists assignments visible in the actor's department/class/assigned scope. */
export function listAssignments(ctx, repo) {
  const { actor, query } = ctx;
  requirePermission(actor, 'assignments.view');
  const assignments = facultyAssignmentsFor(repo, actor);

  let rows = scopedList(
    repo.list('assignments'), actor, query?.departmentId || null, assignments,
  );
  if (actor.role === ROLES.STUDENT) {
    const classId = studentClassId(repo, actor);
    rows = classId ? rows.filter((a) => a.classId === classId) : [];
  }
  if (query?.classId) rows = rows.filter((a) => a.classId === query.classId);
  if (query?.subjectId) rows = rows.filter((a) => a.subjectId === query.subjectId);

  const ownSubmission = actor.role === ROLES.STUDENT
    ? new Map(
      repo.list('submissions', (s) => s.studentUserId === actor.id)
        .map((s) => [s.assignmentId, s]),
    )
    : new Map();

  const enriched = rows.map((assignment) => {
    const submission = ownSubmission.get(assignment.id) || null;
    return {
      ...assignment,
      attachments: attachmentsFor(repo, 'assignment', assignment.id),
      ...(actor.role === ROLES.STUDENT ? {
        status: submission?.status || null,
        marks: submission?.marks ?? null,
        feedback: submission?.feedback ?? null,
      } : {}),
    };
  });

  return paginate(sortByDateDesc(enriched, 'createdAt'), query);
}

/** Creates an assignment for a subject/class within the actor's scope. */
export function createAssignment(ctx, repo, storage) {
  const { actor, body: rawBody, ip } = ctx;
  requirePermission(actor, 'assignments.create');
  const body = assertPlainObject(rawBody);

  const title = validateRequiredString(body.title, 'title', 200);
  const description = validateRequiredString(body.description, 'description', 20000);
  const subjectId = validateRequiredString(body.subjectId, 'subjectId', 120);
  const classId = validateRequiredString(body.classId, 'classId', 120);
  if (!Number.isFinite(Date.parse(body.dueAt))) {
    throw Errors.validation('A valid dueAt timestamp is required', ['dueAt']);
  }
  const dueAt = new Date(body.dueAt).toISOString();

  const facultyAssignments = facultyAssignmentsFor(repo, actor);
  const subject = repo.findById('subjects', subjectId);
  if (!subject) throw Errors.notFound('Subject');
  assertInScope(actor, subject, facultyAssignments);
  const classRow = repo.findById('classes', classId);
  if (!classRow) throw Errors.notFound('Class');
  assertInScope(actor, classRow, facultyAssignments);

  let departmentId = resolveCreateDepartment(actor, body.departmentId || null);
  if (!departmentId) departmentId = subject.departmentId || classRow.departmentId || null;
  if (!departmentId) throw Errors.validation('departmentId is required', ['departmentId']);
  if (subject.departmentId !== departmentId || classRow.departmentId !== departmentId) {
    throw Errors.crossDepartment();
  }
  assertFacultyAssignment(actor, facultyAssignments, subjectId, classId, departmentId);

  const createdAt = nowIso();
  const assignment = repo.insert('assignments', {
    id: randomId('asg'),
    departmentId,
    subjectId,
    classId,
    title,
    description,
    dueAt,
    submissionEnabled: body.submissionEnabled === undefined ? true : Boolean(body.submissionEnabled),
    createdBy: actor.id,
    createdAt,
  });

  saveAttachment(ctx, repo, storage, {
    entityType: 'assignment',
    entityId: assignment.id,
    departmentId,
    body,
  });

  for (const userId of studentsInClass(repo, classId, departmentId)) {
    notify(repo, {
      userId,
      departmentId,
      eventType: 'ASSIGNMENT_CREATED',
      title: `New assignment: ${title}`,
      body: `Due ${dueAt}. ${description.slice(0, 140)}`,
    });
  }

  audit(repo, {
    action: 'ASSIGNMENT_CREATED',
    actorUserId: actor.id,
    departmentId,
    entityType: 'assignment',
    entityId: assignment.id,
    ipAddress: ip || null,
    metadata: { subjectId, classId, dueAt },
  });

  return { ...assignment, attachments: attachmentsFor(repo, 'assignment', assignment.id) };
}

/** Updates an assignment within the actor's scope. */
export function updateAssignment(ctx, repo) {
  const { actor, body: rawBody, ip } = ctx;
  const assignment = loadAssignmentForManage(ctx, repo);
  const body = assertPlainObject(rawBody);
  const patch = { updatedAt: nowIso() };

  if (body.title !== undefined) patch.title = validateRequiredString(body.title, 'title', 200);
  if (body.description !== undefined) {
    patch.description = validateRequiredString(body.description, 'description', 20000);
  }
  if (body.dueAt !== undefined) {
    if (!Number.isFinite(Date.parse(body.dueAt))) {
      throw Errors.validation('Invalid dueAt timestamp', ['dueAt']);
    }
    patch.dueAt = new Date(body.dueAt).toISOString();
  }
  if (body.submissionEnabled !== undefined) {
    patch.submissionEnabled = Boolean(body.submissionEnabled);
  }

  const updated = repo.update('assignments', assignment.id, patch);
  audit(repo, {
    action: 'ASSIGNMENT_UPDATED',
    actorUserId: actor.id,
    departmentId: assignment.departmentId,
    entityType: 'assignment',
    entityId: assignment.id,
    ipAddress: ip || null,
  });
  return { ...updated, attachments: attachmentsFor(repo, 'assignment', updated.id) };
}

/** Deletes an assignment and its dependent submissions within scope. */
export function deleteAssignment(ctx, repo) {
  const { actor, ip } = ctx;
  const assignment = loadAssignmentForManage(ctx, repo);
  for (const submission of repo.list('submissions', (s) => s.assignmentId === assignment.id)) {
    repo.remove('submissions', submission.id);
  }
  for (const attachment of attachmentsFor(repo, 'assignment', assignment.id)) {
    repo.remove('attachments', attachment.id);
  }
  repo.remove('assignments', assignment.id);
  audit(repo, {
    action: 'ASSIGNMENT_DELETED',
    actorUserId: actor.id,
    departmentId: assignment.departmentId,
    entityType: 'assignment',
    entityId: assignment.id,
    ipAddress: ip || null,
  });
  return { id: assignment.id, deleted: true };
}

/** Student submission (or update before review), enforcing deadline and duplicate rules. */
export function submitAssignment(ctx, repo, storage) {
  const { actor, body: rawBody, params, ip } = ctx;
  requirePermission(actor, 'assignments.submit');
  const body = assertPlainObject(rawBody);

  const assignment = repo.findById('assignments', params?.id);
  if (!assignment) throw Errors.notFound('Assignment');
  assertInScope(actor, assignment);
  if (studentClassId(repo, actor) !== assignment.classId
    || actor.departmentId !== assignment.departmentId) {
    throw Errors.forbidden('You are not enrolled in this assignment class');
  }
  if (assignment.submissionEnabled === false) {
    throw Errors.forbidden('Submissions are disabled for this assignment');
  }

  const existing = repo.find(
    'submissions',
    (s) => s.assignmentId === assignment.id && s.studentUserId === actor.id,
  );
  if (existing && SUBMISSION_STATUSES.has(existing.status)) {
    throw Errors.conflict('Submission has already been reviewed and cannot be changed');
  }

  const submittedAt = nowIso();
  const isLate = Date.parse(submittedAt) > Date.parse(assignment.dueAt);
  const status = isLate ? 'late' : 'submitted';
  const submissionId = existing?.id || randomId('subm');

  let attachment;
  if (body.attachmentBase64 || body.attachmentFileName) {
    attachment = saveAttachment(ctx, repo, storage, {
      entityType: 'submission',
      entityId: submissionId,
      departmentId: assignment.departmentId,
      body,
    });
  }

  const record = existing
    ? repo.update('submissions', existing.id, {
      submittedAt,
      status,
      ...(attachment ? { filePath: attachment.storageKey } : {}),
    })
    : repo.insert('submissions', {
      id: submissionId,
      assignmentId: assignment.id,
      departmentId: assignment.departmentId,
      studentUserId: actor.id,
      filePath: attachment?.storageKey || null,
      submittedAt,
      status,
      marks: null,
      feedback: null,
      reviewedBy: null,
      reviewedAt: null,
      createdAt: submittedAt,
    });

  audit(repo, {
    action: 'ASSIGNMENT_SUBMITTED',
    actorUserId: actor.id,
    departmentId: assignment.departmentId,
    entityType: 'submission',
    entityId: record.id,
    ipAddress: ip || null,
    metadata: { assignmentId: assignment.id, status, updated: Boolean(existing) },
  });
  notify(repo, {
    userId: assignment.createdBy,
    departmentId: assignment.departmentId,
    eventType: 'ASSIGNMENT_SUBMITTED',
    title: 'Assignment submitted',
    body: `A student submitted "${assignment.title}" (${status}).`,
  });

  return { ...record, attachments: attachmentsFor(repo, 'submission', record.id) };
}

/** Lists submissions for assignments within the actor's scope. */
export function listSubmissions(ctx, repo) {
  const { actor, query } = ctx;
  requirePermission(actor, 'assignments.submissions.view');
  const assignments = facultyAssignmentsFor(repo, actor);
  const assignmentsById = new Map(repo.list('assignments').map((a) => [a.id, a]));
  const usersById = new Map(repo.list('users').map((u) => [u.id, u]));

  if (query?.assignmentId) {
    const requested = assignmentsById.get(query.assignmentId);
    if (!requested) throw Errors.notFound('Assignment');
    assertInScope(actor, requested, assignments);
    assertFacultyAssignment(
      actor, assignments, requested.subjectId, requested.classId, requested.departmentId,
    );
  }

  let rows = repo.list('submissions').reduce((acc, submission) => {
    const assignment = assignmentsById.get(submission.assignmentId);
    if (!assignment) return acc;
    assertInScope(actor, assignment, assignments);
    assertFacultyAssignment(
      actor, assignments, assignment.subjectId, assignment.classId, assignment.departmentId,
    );
    if (query?.assignmentId && submission.assignmentId !== query.assignmentId) return acc;
    acc.push({
      ...submission,
      assignmentTitle: assignment.title,
      studentName: usersById.get(submission.studentUserId)?.fullName || null,
      attachments: attachmentsFor(repo, 'submission', submission.id),
    });
    return acc;
  }, []);

  if (query?.status) rows = rows.filter((s) => s.status === query.status);
  return paginate(sortByDateDesc(rows, 'submittedAt'), query);
}

/** Grades or returns a submission within the actor's scope. */
export function gradeSubmission(ctx, repo) {
  const { actor, body: rawBody, params, ip } = ctx;
  requirePermission(actor, 'assignments.grade');
  const body = assertPlainObject(rawBody);

  const submission = repo.findById('submissions', params?.id);
  if (!submission) throw Errors.notFound('Submission');
  const assignment = repo.findById('assignments', submission.assignmentId);
  if (!assignment) throw Errors.notFound('Assignment');
  const assignments = facultyAssignmentsFor(repo, actor);
  assertInScope(actor, assignment, assignments);
  assertInScope(actor, {
    ...submission,
    subjectId: assignment.subjectId,
    classId: assignment.classId,
  }, assignments);
  assertFacultyAssignment(
    actor, assignments, assignment.subjectId, assignment.classId, assignment.departmentId,
  );

  const marks = Number(body.marks);
  if (!Number.isFinite(marks) || marks < 0) {
    throw Errors.validation('marks must be a non-negative number', ['marks']);
  }
  if (!SUBMISSION_STATUSES.has(body.status)) {
    throw Errors.validation('status must be reviewed or returned', ['status']);
  }
  const feedback = body.feedback === undefined ? null : String(body.feedback).slice(0, 5000);

  const updated = repo.update('submissions', submission.id, {
    marks,
    feedback,
    status: body.status,
    reviewedBy: actor.id,
    reviewedAt: nowIso(),
  });

  audit(repo, {
    action: 'ASSIGNMENT_GRADED',
    actorUserId: actor.id,
    departmentId: assignment.departmentId,
    entityType: 'submission',
    entityId: submission.id,
    ipAddress: ip || null,
    metadata: { assignmentId: assignment.id, marks, status: body.status },
  });
  notify(repo, {
    userId: submission.studentUserId,
    departmentId: assignment.departmentId,
    eventType: 'ASSIGNMENT_GRADED',
    title: `Assignment ${body.status}`,
    body: `"${assignment.title}" received marks: ${marks}.`,
  });

  return updated;
}
