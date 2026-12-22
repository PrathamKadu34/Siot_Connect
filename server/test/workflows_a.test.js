import test from 'node:test';
import assert from 'node:assert/strict';
import { signQrToken } from '../src/core/crypto.js';
import {
  STRONG_PASSWORD, bootstrapAndLogin, call, newEnv, registerAndApprove, seedInstitution, testConfig,
} from './helpers.js';

test('Workflow 1–3: bootstrap, HOD provisioning, registration & approvals, escalation defense', async () => {
  const env = newEnv();
  const { admin, adminToken } = await bootstrapAndLogin(env);
  assert.equal(admin.role, 'admin');

  const provision = await call(env, 'POST', '/api/v1/system/hods', {
    body: { hods: ['IT', 'CS', 'CE', 'ME', 'AE'].map((departmentId) => ({
      departmentId, fullName: `HOD ${departmentId}`,
      email: `hod.${departmentId.toLowerCase()}@siot.edu`, password: STRONG_PASSWORD,
    })) }, token: adminToken,
  });
  assert.equal(provision.status, 200, JSON.stringify(provision.body));

  const pending = await call(env, 'GET', '/api/v1/approvals', { token: adminToken });
  assert.equal(pending.body.data.items.length, 5);
  const itHod = pending.body.data.items.find((a) => a.departmentId === 'IT');
  const approved = await call(env, 'POST', `/api/v1/approvals/${itHod.id}/approve`, {
    body: {}, token: adminToken,
  });
  assert.equal(approved.status, 200, JSON.stringify(approved.body));
  const hodLogin = await call(env, 'POST', '/api/v1/auth/login', {
    body: { email: itHod.email, password: STRONG_PASSWORD },
  });
  const hodToken = hodLogin.body.data.token;

  // Public registration must never permit Admin or HOD self-promotion.
  const escalate = await call(env, 'POST', '/api/v1/auth/register/hod', {
    body: {
      role: 'admin', fullName: 'Evil User', email: 'evil@siot.edu',
      password: STRONG_PASSWORD, departmentId: 'IT',
    },
  });
  assert.equal(escalate.status, 403, JSON.stringify(escalate.body));

  const staff = await registerAndApprove(env, {
    role: 'staff', departmentId: 'IT', email: 'staff.it@siot.edu',
    fullName: 'Prof. IT', employeeCode: 'EMP-IT-001',
  }, hodToken);
  const student = await registerAndApprove(env, {
    role: 'student', departmentId: 'IT', email: 'student.it@siot.edu',
    fullName: 'Student IT', enrollmentNumber: 'IT2026001',
  }, hodToken);
  assert.equal(staff.user.role, 'staff');
  assert.equal(student.user.role, 'student');

  // Duplicate email / enrollment prevention
  const dupEmail = await call(env, 'POST', '/api/v1/auth/register/student', {
    body: {
      fullName: 'Dup', email: 'student.it@siot.edu', password: STRONG_PASSWORD,
      departmentId: 'IT', enrollmentNumber: 'IT2026999',
    },
  });
  assert.equal(dupEmail.status, 409);
  const dupEnrollment = await call(env, 'POST', '/api/v1/auth/register/student', {
    body: {
      fullName: 'Dup', email: 'other.it@siot.edu', password: STRONG_PASSWORD,
      departmentId: 'IT', enrollmentNumber: 'IT2026001',
    },
  });
  assert.equal(dupEnrollment.status, 409);

  // Rejection with mandatory reason
  const rejReg = await call(env, 'POST', '/api/v1/auth/register/student', {
    body: {
      fullName: 'Rejected Student', email: 'rej.it@siot.edu', password: STRONG_PASSWORD,
      departmentId: 'IT', enrollmentNumber: 'IT2026002',
    },
  });
  assert.equal(rejReg.status, 200);
  const list = await call(env, 'GET', '/api/v1/approvals', { token: hodToken });
  const target = list.body.data.items.find((a) => a.email === 'rej.it@siot.edu');
  const noReason = await call(env, 'POST', `/api/v1/approvals/${target.id}/reject`, {
    body: {}, token: hodToken,
  });
  assert.equal(noReason.status, 400);
  const rejected = await call(env, 'POST', `/api/v1/approvals/${target.id}/reject`, {
    body: { reason: 'Enrollment number not matched in college records' }, token: hodToken,
  });
  assert.equal(rejected.status, 200);
  const rejectedLogin = await call(env, 'POST', '/api/v1/auth/login', {
    body: { email: 'rej.it@siot.edu', password: STRONG_PASSWORD },
  });
  assert.equal(rejectedLogin.status, 403);

  // Workflow 4–5: RBAC + department isolation
  const crossDept = await call(env, 'GET', '/api/v1/users?departmentId=CS', { token: hodToken });
  assert.equal(crossDept.status, 403);
  assert.equal(crossDept.body.error.code, 'CROSS_DEPARTMENT_DENIED');
  const studentApprove = await call(env, 'GET', '/api/v1/approvals', { token: student.token });
  assert.equal(studentApprove.status, 403);
  const studentCreateSession = await call(env, 'POST', '/api/v1/attendance/sessions', {
    body: {}, token: student.token,
  });
  assert.equal(studentCreateSession.status, 403);
});

test('Workflow 6–9: academic setup, signed QR attendance, expiry, replay, reports & correction', async () => {
  const env = newEnv();
  const { adminToken, hodTokens } = await seedInstitution(env);
  const hodToken = hodTokens.IT;

  const year = await call(env, 'POST', '/api/v1/academic/years', {
    body: { label: '2026-27', startDate: '2026-06-01', endDate: '2027-05-31', isActive: true },
    token: adminToken,
  });
  assert.equal(year.status, 200, JSON.stringify(year.body));
  const sem = await call(env, 'POST', '/api/v1/academic/semesters', {
    body: { academicYearId: year.body.data.id, number: 1 }, token: adminToken,
  });
  assert.equal(sem.status, 200, JSON.stringify(sem.body));
  const cls = await call(env, 'POST', '/api/v1/academic/classes', {
    body: { departmentId: 'IT', semesterId: sem.body.data.id, name: 'IT-A' }, token: hodToken,
  });
  assert.equal(cls.status, 200, JSON.stringify(cls.body));
  const sub = await call(env, 'POST', '/api/v1/academic/subjects', {
    body: { departmentId: 'IT', semesterId: sem.body.data.id, code: 'IT101', name: 'Programming' },
    token: hodToken,
  });
  assert.equal(sub.status, 200, JSON.stringify(sub.body));

  const staff = await registerAndApprove(env, {
    role: 'staff', departmentId: 'IT', email: 'fac.it@siot.edu',
    fullName: 'Prof. IT', employeeCode: 'EMP-IT-101',
  }, hodToken);
  const student = await registerAndApprove(env, {
    role: 'student', departmentId: 'IT', email: 'stu.it@siot.edu',
    fullName: 'Student IT', enrollmentNumber: 'IT2026010',
    classId: cls.body.data.id,
  }, hodToken);

  const assign = await call(env, 'POST', '/api/v1/academic/assignments', {
    body: {
      staffUserId: staff.user.id, departmentId: 'IT',
      subjectId: sub.body.data.id, classId: cls.body.data.id,
    }, token: hodToken,
  });
  assert.equal(assign.status, 200, JSON.stringify(assign.body));

  const tt = await call(env, 'POST', '/api/v1/academic/timetables', {
    body: {
      departmentId: 'IT', classId: cls.body.data.id, subjectId: sub.body.data.id,
      dayOfWeek: 1, startTime: '09:00', endTime: '10:00',
    }, token: hodToken,
  });
  assert.equal(tt.status, 200, JSON.stringify(tt.body));

  // Workflow 6: QR session generation
  const session = await call(env, 'POST', '/api/v1/attendance/sessions', {
    body: {
      subjectId: sub.body.data.id, classId: cls.body.data.id,
      date: '2026-12-22', validitySeconds: 60,
    }, token: staff.token,
  });
  assert.equal(session.status, 200, JSON.stringify(session.body));
  const qrToken = session.body.data.qrToken;
  assert.ok(qrToken.startsWith('SIOT1.'));

  // Workflow 7: QR expiration (server clock, not client)
  const expiredQr = signQrToken({
    sessionId: session.body.data.id, expiresAt: Math.floor(Date.now() / 1000) - 10,
    departmentId: 'IT', nonce: 'expired-nonce',
  }, testConfig.jwtSecret);
  const expiredScan = await call(env, 'POST', '/api/v1/attendance/scan', {
    body: { qrToken: expiredQr }, token: student.token,
  });
  assert.equal(expiredScan.status, 400);
  assert.equal(expiredScan.body.error.code, 'QR_EXPIRED');

  const forgedScan = await call(env, 'POST', '/api/v1/attendance/scan', {
    body: { qrToken: 'SIOT1.forged.signature' }, token: student.token,
  });
  assert.equal(forgedScan.status, 400);
  assert.equal(forgedScan.body.error.code, 'QR_INVALID');

  // Workflow 8: valid scan + duplicate prevention
  const scan = await call(env, 'POST', '/api/v1/attendance/scan', {
    body: { qrToken }, token: student.token,
  });
  assert.equal(scan.status, 200, JSON.stringify(scan.body));
  assert.ok(['present', 'late'].includes(scan.body.data.status));

  const duplicate = await call(env, 'POST', '/api/v1/attendance/scan', {
    body: { qrToken }, token: student.token,
  });
  assert.equal(duplicate.status, 409);

  // Workflow 9: reports & admin correction with mandatory reason
  const report = await call(env, 'GET', '/api/v1/attendance/report', { token: hodToken });
  assert.equal(report.status, 200, JSON.stringify(report.body));
  assert.ok(report.body.data.summary.totalRecords >= 1);

  const records = await call(env, 'GET', '/api/v1/attendance/records', { token: adminToken });
  const rec = records.body.data.items[0];
  const noReason = await call(env, 'POST', `/api/v1/attendance/records/${rec.id}/correct`, {
    body: { status: 'excused' }, token: adminToken,
  });
  assert.equal(noReason.status, 400);
  const corrected = await call(env, 'POST', `/api/v1/attendance/records/${rec.id}/correct`, {
    body: { status: 'excused', reason: 'Medical certificate submitted to HOD' }, token: adminToken,
  });
  assert.equal(corrected.status, 200, JSON.stringify(corrected.body));
});
