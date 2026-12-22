import { hashPassword, randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, can, requirePermission, scopeFor } from '../core/permissions.js';
import { isDepartmentCode } from '../core/departments.js';
import {
  assertPlainObject, validateDepartmentCode, validateEmail,
  validatePassword, validateRequiredString,
} from '../core/validation.js';
import {
  audit, notify, nowIso, paginate, resolveCreateDepartment, sortByDateDesc,
} from './helpers.js';

const REGISTRABLE_ROLES = Object.freeze(['hod', 'staff', 'student']);
const PROFILE_COLLECTIONS = Object.freeze({ hod: 'hods', staff: 'staff', student: 'students' });
const APPROVAL_PERMISSIONS = Object.freeze([
  'users.approve.hod', 'users.approve.staff', 'users.approve.student',
]);

/** Never exposes passwordHash in service responses. */
function publicUser(user) {
  if (!user) return null;
  const { passwordHash, ...safe } = user;
  return safe;
}

/** Reads users through the canonical repository listing contract (global scope). */
function allUsers(repo) {
  return repo.listUsers(scopeFor({ role: ROLES.ADMIN }));
}

/** Finds active users entitled to approve a given registration request. */
function approversFor(repo, { roles, departmentId = null, requireApprovedProfile = false }) {
  return allUsers(repo).filter((user) => {
    if (!roles.includes(user.role) || user.status !== 'active') return false;
    if (departmentId && user.departmentId !== departmentId) return false;
    if (requireApprovedProfile) {
      if (!user.departmentId) return false;
      const collection = PROFILE_COLLECTIONS[user.role];
      const profile = collection ? repo.find(collection, (p) => p.userId === user.id) : null;
      if (profile && profile.approvalStatus !== 'approved') return false;
    }
    return true;
  });
}

function profileOf(repo, role, userId) {
  return repo.find(PROFILE_COLLECTIONS[role], (p) => p.userId === userId) || {};
}

function updateProfile(repo, role, userId, patch) {
  const profile = repo.find(PROFILE_COLLECTIONS[role], (p) => p.userId === userId);
  if (!profile) return null;
  return repo.update(
    PROFILE_COLLECTIONS[role],
    profile.id || profile.userId,
    patch,
    profile.id ? 'id' : 'userId',
  );
}

function resolveApprovalTarget(ctx, repo) {
  const user = repo.findUserById(ctx.params?.id);
  if (!user) throw Errors.notFound('User');
  if (!REGISTRABLE_ROLES.includes(user.role)) {
    throw Errors.forbidden('This account cannot be approved through registration');
  }
  requirePermission(ctx.actor, `users.approve.${user.role}`);
  assertInScope(ctx.actor, user);
  if (user.status !== 'pending') throw Errors.conflict('Registration request is not pending');
  return user;
}

/**
 * Self-registration for HOD / Staff / Student. The role is forced from the URL
 * parameter; any attempt to request a privileged role is audited and rejected.
 */
export async function register(ctx, repo) {
  const role = ctx.params?.role;
  if (ctx.actor) {
    // Authenticated account creation still requires an explicit privilege.
    requirePermission(
      ctx.actor,
      role === 'hod'
        ? 'users.manage.all'
        : role === 'staff'
          ? 'users.manage.department'
          : 'users.approve.student',
    );
  }

  const payload = assertPlainObject(ctx.body);
  if (!REGISTRABLE_ROLES.includes(role)) {
    throw Errors.validation('Registration role must be hod, staff or student', ['role']);
  }

  const requestedRole = typeof payload.role === 'string' ? payload.role.trim().toLowerCase() : null;
  if (
    requestedRole
    && requestedRole !== role
    && (requestedRole === ROLES.ADMIN || requestedRole === ROLES.HOD)
  ) {
    audit(repo, {
      action: 'ROLE_ESCALATION_ATTEMPT',
      actorUserId: ctx.actor?.id || null,
      departmentId:
        ctx.actor?.departmentId || (isDepartmentCode(payload.departmentId) ? payload.departmentId : null),
      entityType: 'user',
      reason: `Attempted to register as ${requestedRole} on the ${role} registration route`,
      ipAddress: ctx.ip || null,
    });
    throw Errors.forbidden('Role escalation is not permitted');
  }

  const departmentId = validateDepartmentCode(payload.departmentId);
  if (ctx.actor) {
    // A non-admin actor may only create accounts inside their own department.
    const resolved = resolveCreateDepartment(ctx.actor, departmentId);
    if (resolved !== departmentId) throw Errors.crossDepartment();
  }

  const fullName = validateRequiredString(payload.fullName, 'fullName', 120);
  const email = validateEmail(payload.email);
  const password = validatePassword(payload.password);
  const phone = typeof payload.phone === 'string' && payload.phone.trim()
    ? payload.phone.trim().slice(0, 30)
    : null;

  repo.assertUnique('users', (u) => u.email === email, 'Email is already registered');
  if (repo.findUserByEmail(email)) throw Errors.conflict('Email is already registered');

  let enrollmentNumber = null;
  let employeeCode = null;
  let classId = null;
  let semesterId = null;
  let academicYearId = null;
  if (role === 'student') {
    enrollmentNumber = validateRequiredString(payload.enrollmentNumber, 'enrollmentNumber', 60).toUpperCase();
    repo.assertUnique(
      'students',
      (s) => s.departmentId === departmentId && s.enrollmentNumber === enrollmentNumber,
      'Enrollment number is already registered in this department',
    );
    if (payload.classId) {
      const classRow = repo.findById('classes', payload.classId);
      if (!classRow) throw Errors.validation('Selected class does not exist', ['classId']);
      if (classRow.departmentId !== departmentId) throw Errors.crossDepartment();
      classId = classRow.id;
      semesterId = classRow.semesterId || null;
      const semester = semesterId ? repo.findById('semesters', semesterId) : null;
      academicYearId = semester?.academicYearId || null;
    }
  } else if (role === 'staff') {
    employeeCode = validateRequiredString(payload.employeeCode, 'employeeCode', 60).toUpperCase();
    repo.assertUnique('staff', (s) => s.employeeCode === employeeCode, 'Employee code is already registered');
  } else {
    repo.assertUnique(
      'hods',
      (h) => h.departmentId === departmentId && h.approvalStatus !== 'rejected',
      'A HOD already exists for this department',
    );
    repo.assertUnique(
      'users',
      (u) => u.role === ROLES.HOD && u.departmentId === departmentId && u.status !== 'rejected',
      'A HOD already exists for this department',
    );
  }

  const user = repo.createUser({
    id: randomId('usr'),
    role,
    departmentId,
    email,
    fullName,
    passwordHash: await hashPassword(password),
    status: 'pending',
    phone,
    tokenVersion: 1,
    createdAt: nowIso(),
  });

  const profile = {
    userId: user.id,
    departmentId,
    approvalStatus: 'pending',
    approvedBy: null,
    approvedAt: null,
    rejectionReason: null,
    createdAt: nowIso(),
  };
  if (role === 'hod') {
    repo.insert('hods', { ...profile, designation: 'HOD' });
  } else if (role === 'staff') {
    repo.insert('staff', { ...profile, employeeCode, designation: 'Lecturer' });
  } else {
    repo.insert('students', {
      ...profile,
      enrollmentNumber,
      classId,
      semesterId,
      academicYearId,
    });
  }

  // Notify only users who are authorized to approve this specific role.
  const approvers = role === 'hod'
    ? approversFor(repo, { roles: [ROLES.ADMIN] })
    : role === 'staff'
      ? approversFor(repo, { roles: [ROLES.HOD], departmentId, requireApprovedProfile: true })
      : approversFor(repo, { roles: [ROLES.HOD, ROLES.STAFF], departmentId, requireApprovedProfile: true });
  for (const approver of approvers) {
    notify(repo, {
      userId: approver.id,
      departmentId: approver.departmentId,
      eventType: 'REGISTRATION_PENDING',
      title: `New ${role} registration pending approval`,
      body: `${fullName} (${email}) has requested ${role} access${departmentId ? ` in ${departmentId}` : ''}.`,
    });
  }

  audit(repo, {
    action: 'USER_REGISTERED',
    actorUserId: ctx.actor?.id || user.id,
    departmentId,
    entityType: 'user',
    entityId: user.id,
    ipAddress: ctx.ip || null,
  });

  return {
    ...publicUser(user),
    approvalStatus: 'pending',
    ...(enrollmentNumber ? { enrollmentNumber } : {}),
    ...(employeeCode ? { employeeCode } : {}),
  };
}

/** Paginated pending approval requests visible to the actor's role and scope. */
export function pendingApprovals(ctx, repo) {
  requirePermission(ctx.actor, 'users.approve.student');
  const allowedRoles = APPROVAL_PERMISSIONS
    .filter((permission) => can(ctx.actor.role, permission))
    .map((permission) => permission.replace('users.approve.', ''));
  const scope = scopeFor(ctx.actor);
  const requestedDepartmentId = ctx.query?.departmentId || null;
  if (requestedDepartmentId && scope.mode !== 'global' && requestedDepartmentId !== scope.departmentId) {
    throw Errors.crossDepartment();
  }

  const items = sortByDateDesc(
    allUsers(repo).filter((user) => {
      if (user.status !== 'pending' || !allowedRoles.includes(user.role)) return false;
      if (scope.mode === 'global') {
        return !requestedDepartmentId || user.departmentId === requestedDepartmentId;
      }
      return user.departmentId === scope.departmentId;
    }),
    'createdAt',
  ).map((user) => {
    const profile = profileOf(repo, user.role, user.id);
    return {
      ...publicUser(user),
      approvalStatus: profile.approvalStatus || 'pending',
      ...(user.role === 'student' ? { enrollmentNumber: profile.enrollmentNumber || null } : {}),
      ...(user.role === 'staff' ? { employeeCode: profile.employeeCode || null } : {}),
    };
  });

  return paginate(items, ctx.query);
}

/** Approves a pending registration and activates the account. */
export function approve(ctx, repo) {
  requirePermission(ctx.actor, 'users.approve.student');
  const target = resolveApprovalTarget(ctx, repo);
  const approvedAt = nowIso();

  const user = repo.updateUser(target.id, {
    status: 'active',
    rejectionReason: null,
    updatedAt: approvedAt,
  });
  updateProfile(repo, target.role, target.id, {
    approvalStatus: 'approved',
    approvedBy: ctx.actor.id,
    approvedAt,
    rejectionReason: null,
  });

  notify(repo, {
    userId: target.id,
    departmentId: target.departmentId,
    eventType: 'REGISTRATION_APPROVED',
    title: 'Registration approved',
    body: `Your ${target.role} registration has been approved. You can now sign in.`,
  });
  audit(repo, {
    action: 'USER_APPROVED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'user',
    entityId: target.id,
    reason: `${target.role} registration approved`,
    ipAddress: ctx.ip || null,
  });

  return publicUser(user);
}

/** Rejects a pending registration with a mandatory reason. */
export function reject(ctx, repo) {
  requirePermission(ctx.actor, 'users.approve.student');
  const payload = assertPlainObject(ctx.body);
  const reason = validateRequiredString(payload.reason, 'reason', 500);
  const target = resolveApprovalTarget(ctx, repo);
  const rejectedAt = nowIso();

  const user = repo.updateUser(target.id, {
    status: 'rejected',
    rejectionReason: reason,
    updatedAt: rejectedAt,
  });
  updateProfile(repo, target.role, target.id, {
    approvalStatus: 'rejected',
    approvedBy: ctx.actor.id,
    approvedAt: rejectedAt,
    rejectionReason: reason,
  });

  notify(repo, {
    userId: target.id,
    departmentId: target.departmentId,
    eventType: 'REGISTRATION_REJECTED',
    title: 'Registration rejected',
    body: `Your ${target.role} registration was rejected. Reason: ${reason}`,
  });
  audit(repo, {
    action: 'USER_REJECTED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'user',
    entityId: target.id,
    reason,
    ipAddress: ctx.ip || null,
  });

  return publicUser(user);
}

/** Admin-only account lifecycle control; role and identity fields are immutable. */
export function setAccountStatus(ctx, repo) {
  requirePermission(ctx.actor, 'users.suspend');
  const payload = assertPlainObject(ctx.body);
  const status = payload.status;
  if (!['suspended', 'inactive', 'active'].includes(status)) {
    throw Errors.validation('status must be suspended, inactive or active', ['status']);
  }
  const reason = typeof payload.reason === 'string' && payload.reason.trim()
    ? payload.reason.trim().slice(0, 500)
    : null;
  if (status !== 'active' && !reason) {
    throw Errors.validation('reason is required when changing account status', ['reason']);
  }

  const target = repo.findUserById(ctx.params?.id);
  if (!target) throw Errors.notFound('User');
  if (payload.role && payload.role !== target.role) {
    throw Errors.forbidden('Role cannot be modified');
  }
  if (payload.departmentId && payload.departmentId !== target.departmentId) {
    throw Errors.forbidden('Department cannot be modified');
  }
  if (target.id === ctx.actor.id && status !== 'active') {
    throw Errors.forbidden('You cannot suspend or deactivate your own account');
  }

  const user = repo.updateUser(target.id, {
    status,
    statusReason: reason,
    updatedAt: nowIso(),
  });
  notify(repo, {
    userId: target.id,
    departmentId: target.departmentId,
    eventType: 'ACCOUNT_STATUS_CHANGED',
    title: 'Account status updated',
    body: `Your account status is now ${status}.${reason ? ` Reason: ${reason}` : ''}`,
  });
  audit(repo, {
    action: 'USER_STATUS_CHANGED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'user',
    entityId: target.id,
    reason: reason || `Account set to ${status}`,
    ipAddress: ctx.ip || null,
  });

  return publicUser(user);
}

/** Principal-driven provisioning of exactly one pending HOD per department without one. */
export async function provisionHods(ctx, repo) {
  requirePermission(ctx.actor, 'users.manage.all');
  const payload = assertPlainObject(ctx.body);
  const entries = Array.isArray(payload.hods) ? payload.hods : null;
  if (!entries || entries.length === 0) {
    throw Errors.validation('hods must be a non-empty array', ['hods']);
  }

  const created = [];
  for (const entry of entries) {
    const item = assertPlainObject(entry);
    const departmentId = validateDepartmentCode(item.departmentId);
    const existingHod = repo.find(
      'hods',
      (h) => h.departmentId === departmentId && h.approvalStatus !== 'rejected',
    ) || repo.find(
      'users',
      (u) => u.role === ROLES.HOD && u.departmentId === departmentId && u.status !== 'rejected',
    );
    if (existingHod) continue;

    const fullName = validateRequiredString(item.fullName, 'fullName', 120);
    const email = validateEmail(item.email);
    const password = validatePassword(item.password);
    repo.assertUnique('users', (u) => u.email === email, 'Email is already registered');

    const user = repo.createUser({
      id: randomId('usr'),
      role: ROLES.HOD,
      departmentId,
      email,
      fullName,
      passwordHash: await hashPassword(password),
      status: 'pending',
      phone: null,
      tokenVersion: 1,
      createdAt: nowIso(),
    });
    repo.insert('hods', {
      userId: user.id,
      departmentId,
      designation: 'HOD',
      approvalStatus: 'pending',
      approvedBy: null,
      approvedAt: null,
      createdAt: nowIso(),
    });

    for (const principal of approversFor(repo, { roles: [ROLES.ADMIN] })) {
      notify(repo, {
        userId: principal.id,
        departmentId: principal.departmentId,
        eventType: 'REGISTRATION_PENDING',
        title: 'New HOD pending approval',
        body: `${fullName} (${email}) has been provisioned as HOD for ${departmentId}.`,
      });
    }
    audit(repo, {
      action: 'HOD_PROVISIONED',
      actorUserId: ctx.actor.id,
      departmentId,
      entityType: 'user',
      entityId: user.id,
      ipAddress: ctx.ip || null,
    });
    created.push({ ...publicUser(user), approvalStatus: 'pending' });
  }

  return created;
}
