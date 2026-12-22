import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, can, requirePermission } from '../core/permissions.js';
import { assertPlainObject, validateRequiredString } from '../core/validation.js';
import {
  audit, notify, nowIso, scopedList, sortByDateDesc,
} from './helpers.js';

function validateIssuedAt(value) {
  const issuedAt = validateRequiredString(value, 'issuedAt', 40);
  if (Number.isNaN(Date.parse(issuedAt))) {
    throw Errors.validation('issuedAt must be a valid date', ['issuedAt']);
  }
  return issuedAt;
}

/** Admin-only certificate issuance with unique verification code and student notification. */
export function issueCertificate(ctx, repo) {
  requirePermission(ctx.actor, 'certificates.issue');
  const payload = assertPlainObject(ctx.body);
  const student = repo.findUserById(payload.studentUserId);
  if (!student || student.role !== ROLES.STUDENT) throw Errors.notFound('Student');
  assertInScope(ctx.actor, student);
  if (student.status !== 'active') {
    throw Errors.validation('Certificates can only be issued to active students', ['studentUserId']);
  }
  if (!student.departmentId) {
    throw Errors.validation('Student is not assigned to a department', ['studentUserId']);
  }

  const title = validateRequiredString(payload.title, 'title', 160);
  const issuingAuthority = validateRequiredString(payload.issuingAuthority, 'issuingAuthority', 160);
  const issuedAt = validateIssuedAt(payload.issuedAt);
  const verificationCode = validateRequiredString(payload.verificationCode, 'verificationCode', 80);
  const documentName = validateRequiredString(payload.documentName, 'documentName', 200);

  repo.assertUnique(
    'certificates',
    (c) => c.verificationCode === verificationCode,
    'Verification code is already in use',
  );
  const created = repo.insert('certificates', {
    id: randomId('crt'),
    studentUserId: student.id,
    departmentId: student.departmentId,
    title,
    issuingAuthority,
    issuedAt,
    verificationCode,
    documentName,
    documentPath: documentName,
    issuedBy: ctx.actor.id,
    createdAt: nowIso(),
  });

  notify(repo, {
    userId: student.id,
    departmentId: student.departmentId,
    eventType: 'CERTIFICATE_ISSUED',
    title: 'Certificate issued',
    body: `Your certificate "${title}" has been issued with verification code ${verificationCode}.`,
  });
  audit(repo, {
    action: 'CERTIFICATE_ISSUED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'certificate',
    entityId: created.id,
    reason: verificationCode,
    ipAddress: ctx.ip || null,
  });
  return { ...created, studentName: student.fullName };
}

/** Admin sees all, HOD department, student own; enriches studentName. */
export function listCertificates(ctx, repo) {
  const permission = can(ctx.actor.role, 'certificates.view.all')
    ? 'certificates.view.all'
    : can(ctx.actor.role, 'certificates.view.department')
      ? 'certificates.view.department'
      : 'certificates.view.own';
  requirePermission(ctx.actor, permission);

  const rows = scopedList(
    repo.list('certificates'),
    ctx.actor,
    ctx.query?.departmentId || null,
  );
  const users = new Map(repo.list('users').map((u) => [u.id, u]));
  return sortByDateDesc(rows, 'issuedAt').map((row) => ({
    ...row,
    studentName: users.get(row.studentUserId)?.fullName || null,
  }));
}

/** Public verification lookup; never returns student or document details. */
export function verifyCertificate(ctx, repo) {
  const code = ctx.params?.code || ctx.query?.code;
  if (typeof code !== 'string' || !code.trim()) return { valid: false };
  const certificate = repo.find('certificates', (c) => c.verificationCode === code.trim());
  if (!certificate) return { valid: false };
  return {
    valid: true,
    title: certificate.title,
    issuingAuthority: certificate.issuingAuthority,
    issuedAt: certificate.issuedAt,
  };
}
