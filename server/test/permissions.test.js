import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { can, isValidRole, PERMISSION_SPEC, ROLES, scopeFor } from '../src/core/permissions.js';

test('permission matrix matches canonical shared/permissions.json', () => {
  const raw = JSON.parse(readFileSync(new URL('../../shared/permissions.json', import.meta.url), 'utf8'));
  assert.deepEqual(PERMISSION_SPEC, raw);
});

test('exactly four roles exist', () => {
  assert.deepEqual(Object.keys(PERMISSION_SPEC.roles).sort(), ['admin', 'hod', 'staff', 'student']);
  assert.equal(isValidRole('principal'), false);
  assert.equal(isValidRole('superadmin'), false);
});

test('student cannot hold privileged permissions', () => {
  const forbiddenForStudent = [
    'users.approve.hod', 'users.approve.staff', 'users.approve.student',
    'attendance.qr.generate', 'attendance.correct', 'attendance.view.department',
    'institution.settings.manage', 'assignments.grade', 'notices.create.department',
    'complaints.manage.department', 'certificates.issue',
  ];
  for (const permission of forbiddenForStudent) {
    assert.equal(can(ROLES.STUDENT, permission), false, `student must not have ${permission}`);
  }
});

test('HOD cannot access institution-wide or cross-department privileges', () => {
  for (const permission of [
    'users.approve.hod', 'institution.settings.manage', 'institution.audit.view',
    'users.suspend', 'attendance.view.all', 'attendance.correct',
    'notices.create.institution', 'map.manage.institution', 'certificates.issue',
  ]) {
    assert.equal(can(ROLES.HOD, permission), false, `hod must not have ${permission}`);
  }
});

test('staff cannot approve HOD or staff or change own role', () => {
  for (const permission of [
    'users.approve.hod', 'users.approve.staff', 'users.manage.department',
    'users.suspend', 'institution.permissions.manage', 'attendance.session.create',
  ]) {
    assert.equal(can(ROLES.STAFF, permission), false, `staff must not have ${permission}`);
  }
  assert.equal(can(ROLES.STAFF, 'users.approve.student'), true);
  assert.equal(can(ROLES.STAFF, 'attendance.session.create.assigned'), true);
});

test('scopeFor derives scope from actor, not from request parameters', () => {
  assert.equal(scopeFor({ id: 'u1', role: ROLES.ADMIN, departmentId: null }).mode, 'global');
  const hodScope = scopeFor({ id: 'u2', role: ROLES.HOD, departmentId: 'IT' });
  assert.equal(hodScope.mode, 'department');
  assert.equal(hodScope.departmentId, 'IT');
  const staffScope = scopeFor({ id: 'u3', role: ROLES.STAFF, departmentId: 'CS' }, [
    { subjectId: 's1', classId: 'c1' },
  ]);
  assert.equal(staffScope.mode, 'assigned');
  assert.equal(staffScope.facultyAssignments.length, 1);
  const studentScope = scopeFor({ id: 'u4', role: ROLES.STUDENT, departmentId: 'ME' });
  assert.equal(studentScope.mode, 'self');
  assert.equal(studentScope.userId, 'u4');
});
