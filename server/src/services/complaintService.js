import { createHash } from 'node:crypto';
import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, requirePermission } from '../core/permissions.js';
import { assertPlainObject, validateRequiredString } from '../core/validation.js';
import { audit, nowIso, notify, paginate, sortByDateDesc } from './helpers.js';

const COMPLAINT_CATEGORIES = new Set([
  'lab_equipment', 'classroom', 'internet', 'electrical', 'water', 'cleanliness',
  'administrative', 'other',
]);
const COMPLAINT_STATUSES = new Set([
  'submitted', 'under_review', 'assigned', 'in_progress', 'resolved', 'rejected',
]);

const sha256 = (value) => createHash('sha256').update(String(value)).digest('hex');
const submitterTokenHash = (actor, config) => sha256(`submitter:${config.jwtSecret}:${actor.id}`);

function decodeBase64(value, field) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9+/=\r\n]+$/.test(value)) {
    throw Errors.validation('Invalid base64 file data', [field]);
  }
  const bytes = Buffer.from(value, 'base64');
  if (!bytes.length) throw Errors.validation('Empty file', [field]);
  return bytes;
}

/** Strips secret hashes and never exposes identity for anonymous complaints. */
function publicComplaint(complaint, usersById = null) {
  const { investigationTokenHash, submitterTokenHash: ownerHash, ...safe } = complaint;
  if (safe.isAnonymous) {
    safe.studentUserId = null;
    safe.studentName = null;
  } else if (usersById) {
    safe.studentName = usersById.get(safe.studentUserId)?.fullName || null;
  }
  if (usersById && safe.assignedTo) {
    safe.assignedToName = usersById.get(safe.assignedTo)?.fullName || null;
  }
  return safe;
}

function viewPermission(actor) {
  const map = {
    [ROLES.ADMIN]: 'complaints.view.all',
    [ROLES.HOD]: 'complaints.view.department',
    [ROLES.STAFF]: 'complaints.view.department',
    [ROLES.STUDENT]: 'complaints.view.own',
  };
  return requirePermission(actor, map[actor.role] || 'complaints.view.own');
}

function ownComplaint(actor, complaint, config) {
  if (actor.role === ROLES.ADMIN) return true;
  if (actor.role === ROLES.STUDENT) {
    if (complaint.departmentId !== actor.departmentId) return false;
    return complaint.isAnonymous
      ? complaint.submitterTokenHash === submitterTokenHash(actor, config)
      : complaint.studentUserId === actor.id;
  }
  return complaint.departmentId === actor.departmentId;
}

/** Student complaint submission with optional anonymity and abuse-investigation token. */
export function submitComplaint(ctx, repo, storage) {
  const { actor, body: rawBody, config, ip } = ctx;
  requirePermission(actor, 'complaints.submit');
  const body = assertPlainObject(rawBody);

  const departmentId = actor.departmentId;
  if (!departmentId) throw Errors.forbidden('Account is not assigned to a department');

  const title = validateRequiredString(body.title, 'title', 200);
  const description = validateRequiredString(body.description, 'description', 10000);
  if (!COMPLAINT_CATEGORIES.has(body.category)) {
    throw Errors.validation('Invalid complaint category', ['category']);
  }
  const isAnonymous = Boolean(body.isAnonymous);
  const location = body.location === undefined ? '' : String(body.location).slice(0, 300);

  let imagePath = null;
  let attachment = null;
  if (body.attachmentBase64 || body.attachmentFileName) {
    if (!storage) throw Errors.validation('File storage is unavailable');
    const fileName = validateRequiredString(body.attachmentFileName, 'attachmentFileName', 180);
    const bytes = decodeBase64(body.attachmentBase64, 'attachmentBase64');
    const saved = storage.save({ fileName, mimeType: body.attachmentMimeType, bytes });
    imagePath = saved.key;
    attachment = {
      id: randomId('att'),
      departmentId,
      entityType: 'complaint',
      entityId: null,
      fileName: saved.fileName,
      storageKey: saved.key,
      mimeType: saved.mimeType,
      sizeBytes: saved.sizeBytes,
      uploadedBy: isAnonymous ? null : actor.id,
      createdAt: nowIso(),
    };
  }

  // Anonymous complaints carry only hashes: a one-time secret for abuse investigation
  // and a separate salted per-owner marker so students can list their own submissions.
  const investigationToken = isAnonymous ? randomId('inv') : null;
  const createdAt = nowIso();
  const complaint = repo.insert('complaints', {
    id: randomId('cmp'),
    departmentId,
    studentUserId: isAnonymous ? null : actor.id,
    isAnonymous,
    investigationTokenHash: investigationToken ? sha256(investigationToken) : null,
    submitterTokenHash: isAnonymous ? submitterTokenHash(actor, config) : null,
    category: body.category,
    title,
    description,
    location,
    imagePath,
    status: 'submitted',
    assignedTo: null,
    resolutionNote: null,
    createdAt,
    updatedAt: createdAt,
  });
  if (attachment) repo.insert('attachments', { ...attachment, entityId: complaint.id });

  repo.insert('complaintHistory', {
    id: randomId('ch'),
    complaintId: complaint.id,
    fromStatus: null,
    status: 'submitted',
    note: 'Complaint submitted',
    assignedTo: null,
    actorUserId: isAnonymous ? null : actor.id,
    createdAt,
  });

  const staff = repo.list(
    'users',
    (u) => u.departmentId === departmentId
      && (u.role === ROLES.HOD || u.role === ROLES.STAFF),
  );
  for (const user of staff) {
    notify(repo, {
      userId: user.id,
      departmentId,
      eventType: 'COMPLAINT_SUBMITTED',
      title: 'New department complaint',
      body: `${title} (${body.category}).${isAnonymous ? ' Submitted anonymously.' : ''}`,
    });
  }

  audit(repo, {
    action: 'COMPLAINT_SUBMITTED',
    actorUserId: isAnonymous ? null : actor.id,
    departmentId,
    entityType: 'complaint',
    entityId: complaint.id,
    ipAddress: ip || null,
    metadata: { category: complaint.category, isAnonymous },
  });

  return investigationToken
    ? { ...publicComplaint(complaint), investigationToken }
    : publicComplaint(complaint);
}

/** Lists complaints within the actor's scope with status/category filters. */
export function listComplaints(ctx, repo) {
  const { actor, query, config } = ctx;
  viewPermission(actor);

  if (query?.departmentId && actor.role !== ROLES.ADMIN) {
    assertInScope(actor, { departmentId: query.departmentId });
  }

  const usersById = new Map(repo.list('users').map((u) => [u.id, u]));
  let rows = repo.list('complaints').filter((c) => ownComplaint(actor, c, config));
  if (query?.departmentId) rows = rows.filter((c) => c.departmentId === query.departmentId);
  if (query?.status) rows = rows.filter((c) => c.status === query.status);
  if (query?.category) rows = rows.filter((c) => c.category === query.category);

  const enriched = sortByDateDesc(rows, 'createdAt')
    .map((c) => publicComplaint(c, usersById));
  return paginate(enriched, query);
}

/** Updates complaint status/assignment/resolution with a timeline entry and notification. */
export function updateComplaintStatus(ctx, repo) {
  const { actor, body: rawBody, params, ip } = ctx;
  const permission = actor.role === ROLES.ADMIN
    ? 'complaints.manage.all'
    : actor.role === ROLES.HOD
      ? 'complaints.manage.department'
      : 'complaints.respond';
  requirePermission(actor, permission);
  const body = assertPlainObject(rawBody);

  const complaint = repo.findById('complaints', params?.id);
  if (!complaint) throw Errors.notFound('Complaint');
  assertInScope(actor, complaint);

  if (!COMPLAINT_STATUSES.has(body.status)) {
    throw Errors.validation('Invalid complaint status', ['status']);
  }
  const patch = { status: body.status, updatedAt: nowIso() };
  if (body.assignedTo !== undefined) {
    if (body.assignedTo !== null) {
      const assignee = repo.findUserById(body.assignedTo);
      if (!assignee) throw Errors.notFound('Assignee');
      if (actor.role !== ROLES.ADMIN && assignee.departmentId !== complaint.departmentId) {
        throw Errors.crossDepartment();
      }
      patch.assignedTo = assignee.id;
    } else {
      patch.assignedTo = null;
    }
  }
  if (body.resolutionNote !== undefined) {
    patch.resolutionNote = body.resolutionNote === null
      ? null
      : String(body.resolutionNote).slice(0, 5000);
  }

  const updated = repo.update('complaints', complaint.id, patch);
  repo.insert('complaintHistory', {
    id: randomId('ch'),
    complaintId: complaint.id,
    fromStatus: complaint.status,
    status: updated.status,
    note: patch.resolutionNote ?? null,
    assignedTo: patch.assignedTo ?? null,
    actorUserId: actor.id,
    createdAt: patch.updatedAt,
  });

  if (!complaint.isAnonymous && complaint.studentUserId) {
    notify(repo, {
      userId: complaint.studentUserId,
      departmentId: complaint.departmentId,
      eventType: 'COMPLAINT_STATUS_UPDATED',
      title: `Complaint ${updated.status}`,
      body: `Your complaint "${complaint.title}" is now ${updated.status}.`,
    });
  }

  audit(repo, {
    action: 'COMPLAINT_STATUS_UPDATED',
    actorUserId: actor.id,
    departmentId: complaint.departmentId,
    entityType: 'complaint',
    entityId: complaint.id,
    reason: patch.resolutionNote || null,
    ipAddress: ip || null,
    metadata: { fromStatus: complaint.status, toStatus: updated.status },
  });

  const usersById = new Map(repo.list('users').map((u) => [u.id, u]));
  return publicComplaint(updated, usersById);
}

/** Returns the status timeline for a complaint within the actor's scope. */
export function complaintHistory(ctx, repo) {
  const { actor, params, config } = ctx;
  viewPermission(actor);

  const complaint = repo.findById('complaints', params?.id);
  if (!complaint) throw Errors.notFound('Complaint');
  if (!ownComplaint(actor, complaint, config)) {
    throw complaint.departmentId !== actor.departmentId
      ? Errors.crossDepartment()
      : Errors.forbidden('You may only access your own complaints');
  }

  return repo.list('complaintHistory', (h) => h.complaintId === complaint.id)
    .sort((a, b) => String(a.createdAt || '').localeCompare(String(b.createdAt || '')));
}
