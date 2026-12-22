import test from 'node:test';
import assert from 'node:assert/strict';
import { assertInScope, scopeFor, scopeWhere } from '../src/core/permissions.js';
import { ErrorCode } from '../src/core/errors.js';
import { DevDataProvider } from '../src/core/store/devStore.js';
import { listUsers } from '../src/services/authService.js';

const admin = { id: 'u_admin', role: 'admin', departmentId: null };
const hodIT = { id: 'u_hod_it', role: 'hod', departmentId: 'IT' };
const staffCS = { id: 'u_staff_cs', role: 'staff', departmentId: 'CS' };
const studentME = { id: 'u_student_me', role: 'student', departmentId: 'ME' };
const assignments = [{ subjectId: 's1', classId: 'c1' }];

test('scopeWhere pins non-admin queries to own department', () => {
  assert.deepEqual(scopeWhere(scopeFor(hodIT)), { clause: 'department_id = ?', params: ['IT'] });
  assert.deepEqual(scopeWhere(scopeFor(admin)), { clause: '1 = 1', params: [] });
  assert.deepEqual(scopeWhere(scopeFor(admin), 'CE'), { clause: 'department_id = ?', params: ['CE'] });
});

test('request departmentId cannot expand another department scope', () => {
  assert.throws(
    () => scopeWhere(scopeFor(hodIT), 'CS'),
    (err) => err.code === ErrorCode.CROSS_DEPARTMENT_DENIED,
  );
});

test('assertInScope blocks cross-department entity access for all non-admin roles', () => {
  for (const actor of [hodIT, staffCS, studentME]) {
    assert.throws(
      () => assertInScope(actor, { departmentId: 'AE', userId: 'other' }, assignments),
      (err) => err.code === ErrorCode.CROSS_DEPARTMENT_DENIED,
    );
  }
  assert.equal(assertInScope(admin, { departmentId: 'AE' }).departmentId, 'AE');
});

test('student self-scope blocks access to another student record in same department', () => {
  assert.throws(
    () => assertInScope(studentME, { departmentId: 'ME', studentUserId: 'u_other' }),
    (err) => err.code === ErrorCode.FORBIDDEN,
  );
  assert.equal(assertInScope(studentME, { departmentId: 'ME', studentUserId: 'u_student_me' }).departmentId, 'ME');
});

test('staff assigned-scope enforces faculty subject/class mapping', () => {
  assert.equal(assertInScope(staffCS, { departmentId: 'CS', subjectId: 's1', classId: 'c1' }, assignments).subjectId, 's1');
  assert.throws(
    () => assertInScope(staffCS, { departmentId: 'CS', subjectId: 's2', classId: 'c1' }, assignments),
    (err) => err.code === ErrorCode.FORBIDDEN,
  );
});

test('listUsers returns only department users for HOD, all for Admin, none for Student', () => {
  const repo = new DevDataProvider();
  const seed = [
    { id: 'a', email: 'principal@siot.edu', role: 'admin', departmentId: null },
    { id: 'h', email: 'hod.it@siot.edu', role: 'hod', departmentId: 'IT' },
    { id: 's1', email: 's1.it@siot.edu', role: 'student', departmentId: 'IT' },
    { id: 's2', email: 's2.cs@siot.edu', role: 'student', departmentId: 'CS' },
  ];
  // Seed through the same repository used by services (no hardcoded app accounts).
  for (const user of seed) repo.createUser(user);

  assert.equal(listUsers(hodIT, null, repo).length, 2);
  assert.ok(listUsers(hodIT, null, repo).every((u) => u.departmentId === 'IT'));
  assert.equal(listUsers(admin, null, repo).length, 4);
  assert.throws(() => listUsers(studentME, null, repo), (err) => err.code === ErrorCode.FORBIDDEN);
  assert.throws(() => listUsers(hodIT, 'CS', repo), (err) => err.code === ErrorCode.CROSS_DEPARTMENT_DENIED);
});
