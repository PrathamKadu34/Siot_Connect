import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, can, requirePermission, scopeFor } from '../core/permissions.js';
import {
  assertPlainObject, validateDepartmentCode, validateRequiredString,
} from '../core/validation.js';
import {
  audit, notify, nowIso, paginate, resolveCreateDepartment, sortByDateDesc,
} from './helpers.js';

function preferencesFor(repo, userId) {
  const row = repo.find('notificationPreferences', (p) => p.userId === userId);
  if (!row) return {};
  if (row.preferences && typeof row.preferences === 'object' && !Array.isArray(row.preferences)) {
    return { ...row.preferences };
  }
  return {};
}

function isEventEnabled(preferences, eventType) {
  const setting = preferences?.[eventType];
  if (setting === undefined || setting === null) return true;
  if (typeof setting === 'boolean') return setting;
  if (typeof setting === 'object' && typeof setting.enabled === 'boolean') return setting.enabled;
  return true;
}

/** Lists only the authenticated user's own notifications, newest first. */
export function listNotifications(ctx, repo) {
  requirePermission(ctx.actor, 'notifications.view');
  const unreadOnly = ctx.query?.unreadOnly === 'true' || ctx.query?.unreadOnly === '1'
    || ctx.query?.unreadOnly === true;
  const rows = repo.list('notifications', (n) => n.userId === ctx.actor.id)
    .filter((n) => !unreadOnly || !n.readAt);
  return paginate(sortByDateDesc(rows, 'createdAt'), ctx.query);
}

/** Marks one notification as read; refuses notifications owned by another user. */
export function markRead(ctx, repo) {
  requirePermission(ctx.actor, 'notifications.view');
  const notification = repo.findById('notifications', ctx.params?.id);
  if (!notification) throw Errors.notFound('Notification');
  if (notification.userId !== ctx.actor.id) {
    throw Errors.forbidden('You may only read your own notifications');
  }
  if (notification.readAt) return notification;
  return repo.update('notifications', notification.id, { readAt: nowIso() });
}

/** Marks all of the authenticated user's unread notifications as read. */
export function markAllRead(ctx, repo) {
  requirePermission(ctx.actor, 'notifications.view');
  const timestamp = nowIso();
  let updated = 0;
  for (const notification of repo.list('notifications', (n) => n.userId === ctx.actor.id && !n.readAt)) {
    repo.update('notifications', notification.id, { readAt: timestamp });
    updated += 1;
  }
  return { updated };
}

export function getPreferences(ctx, repo) {
  requirePermission(ctx.actor, 'notifications.preferences.manage');
  return { preferences: preferencesFor(repo, ctx.actor.id) };
}

/** Upserts per-user notification event preferences, merged with existing settings. */
export function updatePreferences(ctx, repo) {
  requirePermission(ctx.actor, 'notifications.preferences.manage');
  const payload = assertPlainObject(ctx.body);
  const incoming = assertPlainObject(payload.preferences);
  for (const [eventType, enabled] of Object.entries(incoming)) {
    if (!eventType || eventType.length > 80) {
      throw Errors.validation('Invalid notification event type', ['preferences']);
    }
    if (typeof enabled !== 'boolean') {
      throw Errors.validation(`Preference for ${eventType} must be a boolean`, ['preferences']);
    }
  }
  const merged = { ...preferencesFor(repo, ctx.actor.id), ...incoming };
  const existing = repo.find('notificationPreferences', (p) => p.userId === ctx.actor.id);
  const timestamp = nowIso();
  if (existing) {
    repo.update('notificationPreferences', existing.id || existing.userId, {
      userId: ctx.actor.id,
      preferences: merged,
      updatedAt: timestamp,
    }, existing.id ? 'id' : 'userId');
  } else {
    repo.insert('notificationPreferences', {
      id: randomId('npr'),
      userId: ctx.actor.id,
      preferences: merged,
      updatedAt: timestamp,
    });
  }
  audit(repo, {
    action: 'NOTIFICATION_PREFERENCES_UPDATED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'notificationPreferences',
    entityId: ctx.actor.id,
    ipAddress: ctx.ip || null,
  });
  return { preferences: merged };
}

/** Broadcasts to active users in the actor's scope, honouring their preferences. */
export function broadcast(ctx, repo) {
  const permission = can(ctx.actor.role, 'notifications.broadcast.institution')
    ? 'notifications.broadcast.institution'
    : 'notifications.broadcast.department';
  requirePermission(ctx.actor, permission);

  const payload = assertPlainObject(ctx.body);
  const title = validateRequiredString(payload.title, 'title', 160);
  const body = validateRequiredString(payload.body, 'body', 2000);
  const eventType = validateRequiredString(payload.eventType, 'eventType', 60).toUpperCase();

  let departmentId = null;
  if (ctx.actor.role === ROLES.ADMIN) {
    if (payload.departmentId) departmentId = validateDepartmentCode(payload.departmentId);
  } else {
    departmentId = resolveCreateDepartment(ctx.actor, payload.departmentId);
    if (!departmentId) throw Errors.forbidden('Account is not assigned to a department');
  }

  const scope = ctx.actor.role === ROLES.ADMIN
    ? scopeFor({ role: ROLES.ADMIN })
    : scopeFor(ctx.actor);
  const eligible = repo.listUsers(scope).filter((user) => {
    if (user.status !== 'active') return false;
    if (departmentId && user.departmentId !== departmentId) return false;
    return isEventEnabled(preferencesFor(repo, user.id), eventType);
  });

  for (const user of eligible) {
    notify(repo, {
      userId: user.id,
      departmentId: user.departmentId,
      eventType,
      title,
      body,
    });
  }
  audit(repo, {
    action: 'NOTIFICATION_BROADCAST',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'notification',
    eventType,
    recipientCount: eligible.length,
    reason: title,
    ipAddress: ctx.ip || null,
  });
  return { sent: eligible.length, recipientCount: eligible.length, eventType, departmentId };
}
