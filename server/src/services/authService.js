import { randomBytes } from 'node:crypto';
import { hashPassword, verifyPassword, signJwt, verifyJwt, randomId, safeEqual } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, requirePermission, scopeFor } from '../core/permissions.js';
import {
  assertPlainObject, normalizeEmail, sanitizeAuthPayload, validateEmail,
  validatePassword, validateRequiredString,
} from '../core/validation.js';

// Random per-process dummy hash equalizes timing when an email does not exist.
const DUMMY_PASSWORD_HASH = await hashPassword(randomBytes(32).toString('hex'));

export function publicUser(user) {
  if (!user) return null;
  const { passwordHash, ...safe } = user;
  return safe;
}

function audit(repo, entry) {
  repo.appendAudit({
    id: randomId('aud'),
    timestamp: new Date().toISOString(),
    ...entry,
  });
}

/**
 * One-time secure creation of the single Principal/Admin account.
 * Requires the high-entropy bootstrap token supplied via server environment.
 */
export async function bootstrapPrincipal(body, config, repo, meta = {}) {
  const payload = assertPlainObject(body);
  if (!config.bootstrapToken) throw Errors.bootstrapInvalidToken();
  if (!safeEqual(payload.bootstrapToken || '', config.bootstrapToken)) {
    audit(repo, { action: 'BOOTSTRAP_REJECTED', actorUserId: null, ipAddress: meta.ip || null });
    throw Errors.bootstrapInvalidToken();
  }
  if (repo.getBootstrapState()) throw Errors.bootstrapDisabled();

  const email = validateEmail(payload.email);
  const fullName = validateRequiredString(payload.fullName, 'fullName', 120);
  const password = validatePassword(payload.password);

  if (repo.findUserByEmail(email)) throw Errors.conflict('Email is already registered');

  const principal = {
    id: randomId('usr'),
    role: ROLES.ADMIN,
    departmentId: null,
    email,
    fullName,
    passwordHash: await hashPassword(password),
    status: 'active',
    tokenVersion: 1,
    createdAt: new Date().toISOString(),
  };
  const created = repo.completeBootstrap(principal);
  audit(repo, {
    action: 'SYSTEM_BOOTSTRAP_PRINCIPAL',
    actorUserId: created.id,
    entityType: 'user',
    entityId: created.id,
    ipAddress: meta.ip || null,
  });
  return { user: publicUser(created) };
}

/** Authenticates with email + password and issues a short-lived signed JWT. */
export async function login(body, config, repo, meta = {}) {
  const { email, password } = sanitizeAuthPayload(body);
  const user = repo.findUserByEmail(email);
  const hashValid = await verifyPassword(password, user?.passwordHash || DUMMY_PASSWORD_HASH);

  if (!user || !hashValid) {
    audit(repo, {
      action: 'AUTH_LOGIN_FAILED',
      actorUserId: user?.id || null,
      ipAddress: meta.ip || null,
    });
    throw Errors.invalidCredentials();
  }
  if (user.status !== 'active') {
    throw Errors.accountNotActive(user.status);
  }

  const { token, claims } = signJwt(
    {
      sub: user.id,
      role: user.role,
      departmentId: user.departmentId,
      status: user.status,
      tokenVersion: user.tokenVersion,
    },
    config.jwtSecret,
    {
      ttlSeconds: config.jwtTtlSeconds,
      issuer: config.jwtIssuer,
      audience: config.jwtAudience,
    },
  );

  audit(repo, {
    action: 'AUTH_LOGIN_SUCCESS',
    actorUserId: user.id,
    departmentId: user.departmentId,
    entityType: 'session',
    entityId: claims.jti,
    ipAddress: meta.ip || null,
  });

  return {
    token,
    expiresAt: claims.exp,
    user: publicUser(user),
  };
}

/** Verifies JWT, revocation list, persisted account status and token version. */
export function authenticate(token, config, repo) {
  const claims = verifyJwt(token, config.jwtSecret, {
    issuer: config.jwtIssuer,
    audience: config.jwtAudience,
  });
  if (repo.isTokenRevoked(claims.jti)) throw Errors.tokenRevoked();

  const user = repo.findUserById(claims.sub);
  if (!user) throw Errors.unauthenticated('Account no longer exists');
  if (user.status !== 'active') throw Errors.accountNotActive(user.status);
  if (user.tokenVersion !== claims.tokenVersion) throw Errors.tokenRevoked();

  return {
    id: user.id,
    email: user.email,
    fullName: user.fullName,
    role: user.role,
    departmentId: user.departmentId,
    status: user.status,
    tokenVersion: user.tokenVersion,
    jti: claims.jti,
    exp: claims.exp,
  };
}

export function getMe(actor, repo) {
  const user = repo.findUserById(actor.id);
  if (!user) throw Errors.notFound('User');
  return publicUser(user);
}

export function logout(actor, config, repo, meta = {}) {
  repo.revokeToken(actor.jti, actor.exp);
  audit(repo, {
    action: 'AUTH_LOGOUT',
    actorUserId: actor.id,
    departmentId: actor.departmentId,
    entityType: 'session',
    entityId: actor.jti,
    ipAddress: meta.ip || null,
  });
  return { signedOut: true };
}

/** Rotates password hash and increments tokenVersion to invalidate all old sessions. */
export async function changePassword(actor, body, config, repo, meta = {}) {
  requirePermission(actor, 'password.change.self');
  const payload = assertPlainObject(body);
  const currentPassword = typeof payload.currentPassword === 'string' ? payload.currentPassword : '';
  const newPassword = validatePassword(payload.newPassword);
  const user = repo.findUserById(actor.id);
  if (!user || !(await verifyPassword(currentPassword, user.passwordHash))) {
    throw Errors.invalidCredentials();
  }
  if (await verifyPassword(newPassword, user.passwordHash)) {
    throw Errors.validation('New password must differ from the current password', ['newPassword']);
  }
  repo.updateUser(user.id, {
    passwordHash: await hashPassword(newPassword),
    tokenVersion: user.tokenVersion + 1,
    updatedAt: new Date().toISOString(),
  });
  repo.revokeToken(actor.jti, actor.exp);
  audit(repo, {
    action: 'AUTH_PASSWORD_CHANGED',
    actorUserId: user.id,
    departmentId: user.departmentId,
    entityType: 'user',
    entityId: user.id,
    ipAddress: meta.ip || null,
  });
  return { requireReauth: true };
}

/** Lists accounts strictly within the authenticated actor's scope. */
export function listUsers(actor, requestedDepartmentId, repo) {
  requirePermission(actor, actor.role === ROLES.ADMIN ? 'users.view.all' : 'users.view.department');
  assertInScope(actor, { departmentId: requestedDepartmentId || actor.departmentId });
  return repo.listUsers(scopeFor(actor), requestedDepartmentId).map(publicUser);
}
