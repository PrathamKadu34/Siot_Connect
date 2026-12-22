import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, requirePermission } from '../core/permissions.js';
import { assertPlainObject, validateDepartmentCode, validateRequiredString } from '../core/validation.js';
import {
  audit, nowIso, notify, paginate, resolveCreateDepartment, sortByDateDesc,
} from './helpers.js';

const NOTICE_CATEGORIES = new Set([
  'general', 'academic', 'examination', 'events', 'holidays', 'department_specific', 'emergency',
]);

function decodeBase64(value, field) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9+/=\r\n]+$/.test(value)) {
    throw Errors.validation('Invalid base64 file data', [field]);
  }
  const bytes = Buffer.from(value, 'base64');
  if (!bytes.length) throw Errors.validation('Empty file', [field]);
  return bytes;
}

function attachmentsFor(repo, noticeId) {
  return repo.list('attachments', (a) => a.entityType === 'notice' && a.entityId === noticeId);
}

function saveAttachment(ctx, repo, storage, notice, body) {
  if (!body.attachmentBase64 && !body.attachmentFileName) return;
  if (!storage) throw Errors.validation('File storage is unavailable');
  const fileName = validateRequiredString(body.attachmentFileName, 'attachmentFileName', 180);
  const bytes = decodeBase64(body.attachmentBase64, 'attachmentBase64');
  const saved = storage.save({ fileName, mimeType: body.attachmentMimeType, bytes });
  repo.insert('attachments', {
    id: randomId('att'),
    departmentId: notice.departmentId,
    entityType: 'notice',
    entityId: notice.id,
    fileName: saved.fileName,
    storageKey: saved.key,
    mimeType: saved.mimeType,
    sizeBytes: saved.sizeBytes,
    uploadedBy: ctx.actor.id,
    createdAt: nowIso(),
  });
}

function eligibleUsers(repo, departmentId) {
  const users = repo.list('users', (u) => u.status === 'active' || !u.status);
  return departmentId ? users.filter((u) => u.departmentId === departmentId) : users;
}

function managePermission(actor) {
  return requirePermission(
    actor,
    actor.role === ROLES.ADMIN ? 'notices.manage.institution' : 'notices.manage.department',
  );
}

function loadNoticeForManage(ctx, repo) {
  const { actor, params } = ctx;
  managePermission(actor);
  const notice = repo.findById('notices', params?.id);
  if (!notice) throw Errors.notFound('Notice');
  assertInScope(actor, notice);
  return notice;
}

/** Lists non-archived institution-wide and own-department notices. */
export function listNotices(ctx, repo) {
  const { actor, query } = ctx;
  requirePermission(actor, 'notices.view');

  const requestedDepartmentId = query?.departmentId || null;
  if (requestedDepartmentId && actor.role !== ROLES.ADMIN) {
    assertInScope(actor, { departmentId: requestedDepartmentId });
  }

  let rows = repo.list('notices', (n) => !n.archived);
  if (actor.role !== ROLES.ADMIN) {
    rows = rows.filter((n) => n.departmentId === null || n.departmentId === actor.departmentId);
  } else if (requestedDepartmentId) {
    rows = rows.filter((n) => n.departmentId === requestedDepartmentId);
  }
  if (query?.category) rows = rows.filter((n) => n.category === query.category);
  if (query?.pinned !== undefined) {
    const wantPinned = String(query.pinned).toLowerCase() === 'true';
    rows = rows.filter((n) => Boolean(n.pinned) === wantPinned);
  }

  const sorted = sortByDateDesc(rows, 'publishedAt')
    .sort((a, b) => Number(Boolean(b.pinned)) - Number(Boolean(a.pinned)));

  const enriched = sorted.map((notice) => ({
    ...notice,
    attachments: attachmentsFor(repo, notice.id),
  }));
  return paginate(enriched, query);
}

/** Creates an institution-wide (Admin) or department (HOD/Staff) notice. */
export function createNotice(ctx, repo, storage) {
  const { actor, body: rawBody, ip } = ctx;
  requirePermission(
    actor,
    actor.role === ROLES.ADMIN ? 'notices.create.institution' : 'notices.create.department',
  );
  const body = assertPlainObject(rawBody);

  const title = validateRequiredString(body.title, 'title', 200);
  const text = validateRequiredString(body.body, 'body', 20000);
  if (!NOTICE_CATEGORIES.has(body.category)) {
    throw Errors.validation('Invalid notice category', ['category']);
  }
  const departmentId = resolveCreateDepartment(actor, body.departmentId ?? null);
  let expiresAt = null;
  if (body.expiresAt !== undefined && body.expiresAt !== null && body.expiresAt !== '') {
    if (!Number.isFinite(Date.parse(body.expiresAt))) {
      throw Errors.validation('Invalid expiresAt timestamp', ['expiresAt']);
    }
    expiresAt = new Date(body.expiresAt).toISOString();
  }

  const publishedAt = nowIso();
  const notice = repo.insert('notices', {
    id: randomId('ntc'),
    departmentId: departmentId ?? null,
    category: body.category,
    title,
    body: text,
    pinned: Boolean(body.pinned),
    publishedAt,
    expiresAt,
    archived: false,
    createdBy: actor.id,
    createdAt: publishedAt,
  });

  saveAttachment(ctx, repo, storage, notice, body);

  for (const user of eligibleUsers(repo, notice.departmentId)) {
    if (user.id === actor.id) continue;
    notify(repo, {
      userId: user.id,
      departmentId: notice.departmentId,
      eventType: 'NOTICE_PUBLISHED',
      title: `New notice: ${title}`,
      body: text.slice(0, 180),
    });
  }

  audit(repo, {
    action: 'NOTICE_CREATED',
    actorUserId: actor.id,
    departmentId: notice.departmentId,
    entityType: 'notice',
    entityId: notice.id,
    ipAddress: ip || null,
    metadata: { category: notice.category, pinned: notice.pinned },
  });

  return { ...notice, attachments: attachmentsFor(repo, notice.id) };
}

/** Updates a notice inside the actor's scope. */
export function updateNotice(ctx, repo) {
  const { actor, body: rawBody, ip } = ctx;
  const notice = loadNoticeForManage(ctx, repo);
  const body = assertPlainObject(rawBody);
  const patch = { updatedAt: nowIso() };

  if (body.title !== undefined) patch.title = validateRequiredString(body.title, 'title', 200);
  if (body.body !== undefined) patch.body = validateRequiredString(body.body, 'body', 20000);
  if (body.category !== undefined) {
    if (!NOTICE_CATEGORIES.has(body.category)) {
      throw Errors.validation('Invalid notice category', ['category']);
    }
    patch.category = body.category;
  }
  if (body.pinned !== undefined) patch.pinned = Boolean(body.pinned);
  if (body.expiresAt !== undefined) {
    if (body.expiresAt === null || body.expiresAt === '') {
      patch.expiresAt = null;
    } else {
      if (!Number.isFinite(Date.parse(body.expiresAt))) {
        throw Errors.validation('Invalid expiresAt timestamp', ['expiresAt']);
      }
      patch.expiresAt = new Date(body.expiresAt).toISOString();
    }
  }
  if (body.departmentId !== undefined) {
    if (actor.role !== ROLES.ADMIN) {
      if (body.departmentId !== notice.departmentId) throw Errors.crossDepartment();
    } else if (body.departmentId === null) {
      patch.departmentId = null;
    } else {
      patch.departmentId = validateDepartmentCode(body.departmentId);
    }
  }

  const updated = repo.update('notices', notice.id, patch);
  audit(repo, {
    action: 'NOTICE_UPDATED',
    actorUserId: actor.id,
    departmentId: updated.departmentId,
    entityType: 'notice',
    entityId: updated.id,
    ipAddress: ip || null,
  });
  return { ...updated, attachments: attachmentsFor(repo, updated.id) };
}

/** Archives a notice instead of deleting its audit-visible record. */
export function deleteNotice(ctx, repo) {
  const { actor, ip } = ctx;
  const notice = loadNoticeForManage(ctx, repo);
  const updated = repo.update('notices', notice.id, {
    archived: true,
    archivedAt: nowIso(),
    archivedBy: actor.id,
  });
  audit(repo, {
    action: 'NOTICE_ARCHIVED',
    actorUserId: actor.id,
    departmentId: notice.departmentId,
    entityType: 'notice',
    entityId: notice.id,
    ipAddress: ip || null,
  });
  return updated;
}
