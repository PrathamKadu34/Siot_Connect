import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, can, requirePermission } from '../core/permissions.js';
import { assertPlainObject, validateRequiredString } from '../core/validation.js';
import {
  audit, nowIso, notify, paginate, resolveCreateDepartment, sortByDateDesc,
} from './helpers.js';

const MATERIAL_TYPES = new Set([
  'pdf', 'video_link', 'external_link', 'notes', 'question_paper', 'practical', 'programming',
]);
const DEFAULT_LICENSE = 'Institutionally authorized use only';

function decodeBase64(value) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9+/=\r\n]+$/.test(value)) {
    throw Errors.validation('Invalid base64 file data', ['base64']);
  }
  const bytes = Buffer.from(value, 'base64');
  if (!bytes.length) throw Errors.validation('Empty file', ['base64']);
  return bytes;
}

function isVisible(actor, material) {
  if (material.archived) return false;
  if (material.departmentId === null || actor.role === ROLES.ADMIN) return true;
  return material.departmentId === actor.departmentId;
}

function bookmarkedMaterialIds(repo, actorId) {
  return new Set(
    repo.list('bookmarks', (b) => b.userId === actorId).map((b) => b.materialId),
  );
}

function activeUsers(repo, departmentId) {
  const users = repo.list('users', (u) => u.status === 'active' || !u.status);
  return departmentId ? users.filter((u) => u.departmentId === departmentId) : users;
}

function trackView(ctx, repo, materialId) {
  const rows = repo.list('recentlyViewed', (r) => r.userId === ctx.actor.id);
  for (const row of rows.filter((r) => r.materialId === materialId)) {
    repo.remove('recentlyViewed', row.id);
  }
  repo.insert('recentlyViewed', {
    id: randomId('rview'),
    userId: ctx.actor.id,
    materialId,
    viewedAt: nowIso(),
  });
  // Keep each user's history bounded.
  const remaining = repo.list('recentlyViewed', (r) => r.userId === ctx.actor.id)
    .sort((a, b) => String(b.viewedAt || '').localeCompare(String(a.viewedAt || '')));
  for (const stale of remaining.slice(50)) repo.remove('recentlyViewed', stale.id);
}

function bookmarkPermission(actor) {
  requirePermission(actor, 'learning.view');
  if (can(actor.role, 'learning.bookmark')) requirePermission(actor, 'learning.bookmark');
}

/** Lists visible study materials with filters, bookmark flags and view tracking. */
export function listMaterials(ctx, repo) {
  const { actor, query } = ctx;
  requirePermission(actor, 'learning.view');

  if (query?.departmentId && actor.role !== ROLES.ADMIN) {
    assertInScope(actor, { departmentId: query.departmentId });
  }

  let rows = repo.list('materials').filter((m) => isVisible(actor, m));
  if (query?.departmentId) rows = rows.filter((m) => m.departmentId === query.departmentId);
  if (query?.subjectId) rows = rows.filter((m) => m.subjectId === query.subjectId);
  if (query?.semesterId) rows = rows.filter((m) => m.semesterId === query.semesterId);
  if (query?.type) rows = rows.filter((m) => m.type === query.type);
  if (query?.q) {
    const term = String(query.q).trim().toLowerCase();
    rows = rows.filter((m) => [m.title, m.description, m.urlOrPath, m.licenseNote]
      .some((field) => String(field || '').toLowerCase().includes(term)));
  }

  const bookmarks = bookmarkedMaterialIds(repo, actor.id);
  const enriched = rows.map((material) => ({
    ...material,
    bookmarked: bookmarks.has(material.id),
  }));

  if (String(query?.track || '').toLowerCase() === 'true') {
    for (const item of enriched) trackView(ctx, repo, item.id);
  }

  return paginate(sortByDateDesc(enriched, 'createdAt'), query);
}

/** Uploads a study material or file into the actor's department scope. */
export function uploadMaterial(ctx, repo, storage) {
  const { actor, body: rawBody, ip } = ctx;
  requirePermission(actor, 'learning.upload');
  const body = assertPlainObject(rawBody);

  const title = validateRequiredString(body.title, 'title', 200);
  if (!MATERIAL_TYPES.has(body.type)) {
    throw Errors.validation('Invalid material type', ['type']);
  }
  const departmentId = resolveCreateDepartment(actor, body.departmentId ?? null);

  let subjectId = body.subjectId || null;
  let semesterId = body.semesterId || null;
  if (subjectId) {
    const subject = repo.findById('subjects', subjectId);
    if (!subject) throw Errors.notFound('Subject');
    assertInScope(actor, subject);
    if (departmentId && subject.departmentId !== departmentId) throw Errors.crossDepartment();
  }
  if (semesterId) {
    const semester = repo.findById('semesters', semesterId);
    if (!semester) throw Errors.notFound('Semester');
  }

  let urlOrPath = typeof body.urlOrPath === 'string' ? body.urlOrPath.trim() : '';
  let fileMeta = {};
  let attachment = null;
  const hasFile = Boolean(body.base64 || body.fileName);
  if (hasFile) {
    if (!storage) throw Errors.validation('File storage is unavailable');
    const fileName = validateRequiredString(body.fileName, 'fileName', 180);
    const bytes = decodeBase64(body.base64);
    const saved = storage.save({ fileName, mimeType: body.mimeType, bytes });
    urlOrPath = saved.key;
    fileMeta = { fileName: saved.fileName, mimeType: saved.mimeType, sizeBytes: saved.sizeBytes };
    attachment = {
      id: randomId('att'),
      departmentId: departmentId ?? null,
      entityType: 'material',
      entityId: null,
      fileName: saved.fileName,
      storageKey: saved.key,
      mimeType: saved.mimeType,
      sizeBytes: saved.sizeBytes,
      uploadedBy: actor.id,
      createdAt: nowIso(),
    };
  } else if (!urlOrPath) {
    throw Errors.validation('urlOrPath or a file upload is required', ['urlOrPath']);
  } else if (body.type === 'video_link' || body.type === 'external_link') {
    if (!/^https?:\/\//i.test(urlOrPath)) {
      throw Errors.validation('Links must use http or https', ['urlOrPath']);
    }
  }

  const material = repo.insert('materials', {
    id: randomId('mat'),
    title,
    type: body.type,
    urlOrPath,
    departmentId: departmentId ?? null,
    subjectId,
    semesterId,
    licenseNote: body.licenseNote || DEFAULT_LICENSE,
    createdBy: actor.id,
    createdAt: nowIso(),
    ...fileMeta,
  });
  if (attachment) {
    repo.insert('attachments', { ...attachment, entityId: material.id });
  }

  for (const user of activeUsers(repo, material.departmentId)) {
    if (user.id === actor.id) continue;
    notify(repo, {
      userId: user.id,
      departmentId: material.departmentId,
      eventType: 'MATERIAL_UPLOADED',
      title: `New study material: ${title}`,
      body: `Type: ${material.type}.`,
    });
  }

  audit(repo, {
    action: 'MATERIAL_UPLOADED',
    actorUserId: actor.id,
    departmentId: material.departmentId,
    entityType: 'material',
    entityId: material.id,
    ipAddress: ip || null,
    metadata: { type: material.type, subjectId, semesterId },
  });

  return { ...material, bookmarked: false, attachments: attachment ? [{ ...attachment, entityId: material.id }] : [] };
}

/** Updates a material (Admin/HOD only) within scope. */
export function updateMaterial(ctx, repo) {
  const { actor, body: rawBody, params, ip } = ctx;
  requirePermission(actor, 'learning.manage');

  const material = repo.findById('materials', params?.id);
  if (!material) throw Errors.notFound('Material');
  assertInScope(actor, material);
  const body = assertPlainObject(rawBody);
  const patch = { updatedAt: nowIso() };

  if (body.title !== undefined) patch.title = validateRequiredString(body.title, 'title', 200);
  if (body.type !== undefined) {
    if (!MATERIAL_TYPES.has(body.type)) throw Errors.validation('Invalid material type', ['type']);
    patch.type = body.type;
  }
  if (body.urlOrPath !== undefined) {
    patch.urlOrPath = validateRequiredString(body.urlOrPath, 'urlOrPath', 2000);
  }
  if (body.licenseNote !== undefined) patch.licenseNote = String(body.licenseNote).slice(0, 1000);
  if (body.subjectId !== undefined) {
    if (body.subjectId !== null) {
      const subject = repo.findById('subjects', body.subjectId);
      if (!subject) throw Errors.notFound('Subject');
      assertInScope(actor, subject);
    }
    patch.subjectId = body.subjectId || null;
  }
  if (body.semesterId !== undefined) {
    if (body.semesterId !== null && !repo.findById('semesters', body.semesterId)) {
      throw Errors.notFound('Semester');
    }
    patch.semesterId = body.semesterId || null;
  }
  if (body.departmentId !== undefined) {
    if (actor.role !== ROLES.ADMIN) {
      if (body.departmentId !== material.departmentId) throw Errors.crossDepartment();
    } else {
      patch.departmentId = body.departmentId || null;
    }
  }

  const updated = repo.update('materials', material.id, patch);
  audit(repo, {
    action: 'MATERIAL_UPDATED',
    actorUserId: actor.id,
    departmentId: updated.departmentId,
    entityType: 'material',
    entityId: updated.id,
    ipAddress: ip || null,
  });
  return { ...updated, bookmarked: bookmarkedMaterialIds(repo, actor.id).has(updated.id) };
}

/** Deletes a material (Admin/HOD only) and cleans up bookmarks/history. */
export function deleteMaterial(ctx, repo) {
  const { actor, params, ip } = ctx;
  requirePermission(actor, 'learning.manage');
  const material = repo.findById('materials', params?.id);
  if (!material) throw Errors.notFound('Material');
  assertInScope(actor, material);

  for (const bookmark of repo.list('bookmarks', (b) => b.materialId === material.id)) {
    repo.remove('bookmarks', bookmark.id);
  }
  for (const view of repo.list('recentlyViewed', (r) => r.materialId === material.id)) {
    repo.remove('recentlyViewed', view.id);
  }
  for (const attachment of repo.list('attachments', (a) => (
    a.entityType === 'material' && a.entityId === material.id
  ))) {
    repo.remove('attachments', attachment.id);
  }
  repo.remove('materials', material.id);
  audit(repo, {
    action: 'MATERIAL_DELETED',
    actorUserId: actor.id,
    departmentId: material.departmentId,
    entityType: 'material',
    entityId: material.id,
    ipAddress: ip || null,
  });
  return { id: material.id, deleted: true };
}

/** Toggles a bookmark for a visible material. */
export function toggleBookmark(ctx, repo) {
  const { actor, params, ip } = ctx;
  bookmarkPermission(actor);

  const material = repo.findById('materials', params?.id);
  if (!material) throw Errors.notFound('Material');
  if (!isVisible(actor, material)) throw Errors.crossDepartment();

  const existing = repo.find(
    'bookmarks',
    (b) => b.userId === actor.id && b.materialId === material.id,
  );
  let bookmarked;
  if (existing) {
    repo.remove('bookmarks', existing.id);
    bookmarked = false;
  } else {
    repo.insert('bookmarks', {
      id: randomId('bmk'),
      userId: actor.id,
      materialId: material.id,
      createdAt: nowIso(),
    });
    bookmarked = true;
  }

  audit(repo, {
    action: 'MATERIAL_BOOKMARK_TOGGLED',
    actorUserId: actor.id,
    departmentId: actor.departmentId,
    entityType: 'material',
    entityId: material.id,
    ipAddress: ip || null,
    metadata: { bookmarked },
  });
  return { materialId: material.id, bookmarked };
}

/** Returns the actor's recently viewed materials, resolved and scope-checked. */
export function recentMaterials(ctx, repo) {
  const { actor } = ctx;
  requirePermission(actor, 'learning.view');
  const bookmarks = bookmarkedMaterialIds(repo, actor.id);

  const views = repo.list('recentlyViewed', (r) => r.userId === actor.id)
    .sort((a, b) => String(b.viewedAt || '').localeCompare(String(a.viewedAt || '')));
  const seen = new Set();
  const result = [];
  for (const view of views) {
    if (seen.has(view.materialId)) continue;
    seen.add(view.materialId);
    const material = repo.findById('materials', view.materialId);
    if (!material || !isVisible(actor, material)) continue;
    result.push({ ...material, bookmarked: bookmarks.has(material.id), viewedAt: view.viewedAt });
  }
  return result;
}
