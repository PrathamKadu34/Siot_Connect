import test from 'node:test';
import assert from 'node:assert/strict';
import { STRONG_PASSWORD, call, newEnv, registerAndApprove, seedInstitution } from './helpers.js';

async function setupCampus() {
  const env = newEnv();
  const { adminToken, hodTokens } = await seedInstitution(env);
  const hodToken = hodTokens.IT;

  const year = await call(env, 'POST', '/api/v1/academic/years', {
    body: { label: '2026-27', startDate: '2026-06-01', endDate: '2027-05-31', isActive: true },
    token: adminToken,
  });
  const sem = await call(env, 'POST', '/api/v1/academic/semesters', {
    body: { academicYearId: year.body.data.id, number: 1 }, token: adminToken,
  });
  const cls = await call(env, 'POST', '/api/v1/academic/classes', {
    body: { departmentId: 'IT', semesterId: sem.body.data.id, name: 'IT-A' }, token: hodToken,
  });
  const sub = await call(env, 'POST', '/api/v1/academic/subjects', {
    body: { departmentId: 'IT', semesterId: sem.body.data.id, code: 'IT201', name: 'Web Tech' },
    token: hodToken,
  });
  const staff = await registerAndApprove(env, {
    role: 'staff', departmentId: 'IT', email: 'fac2.it@siot.edu',
    fullName: 'Prof. Web', employeeCode: 'EMP-IT-201',
  }, hodToken);
  const student = await registerAndApprove(env, {
    role: 'student', departmentId: 'IT', email: 'stu2.it@siot.edu',
    fullName: 'Student Web', enrollmentNumber: 'IT2026020', classId: cls.body.data.id,
  }, hodToken);
  return {
    env, adminToken, hodToken, staff, student,
    classId: cls.body.data.id, subjectId: sub.body.data.id, semesterId: sem.body.data.id,
  };
}

test('Workflow 10–13: notices, assignments, learning hub, campus map and complaints', async () => {
  const s = await setupCampus();
  const { env, adminToken, hodToken, staff, student, classId, subjectId, semesterId } = s;

  // Notices
  const instNotice = await call(env, 'POST', '/api/v1/notices', {
    body: { title: 'Semester start', body: 'Classes begin Monday', category: 'academic', pinned: true },
    token: adminToken,
  });
  assert.equal(instNotice.status, 200, JSON.stringify(instNotice.body));
  const deptNotice = await call(env, 'POST', '/api/v1/notices', {
    body: { title: 'IT Lab timing', body: 'Lab 3 shifted', category: 'department_specific', departmentId: 'IT' },
    token: hodToken,
  });
  assert.equal(deptNotice.status, 200, JSON.stringify(deptNotice.body));
  const ceHodLogin = await call(env, 'POST', '/api/v1/auth/login', {
    body: { email: 'hod.ce@siot.edu', password: STRONG_PASSWORD },
  });
  const otherDeptNotice = await call(env, 'POST', '/api/v1/notices', {
    body: { title: 'CE workshop', body: 'Civil only', category: 'events', departmentId: 'CE' },
    token: ceHodLogin.body.data.token,
  });
  assert.equal(otherDeptNotice.status, 200);
  const studentNotices = await call(env, 'GET', '/api/v1/notices', { token: student.token });
  assert.equal(studentNotices.status, 200);
  assert.ok(studentNotices.body.data.items.some((n) => n.title === 'Semester start'));
  assert.ok(studentNotices.body.data.items.some((n) => n.title === 'IT Lab timing'));
  assert.ok(!studentNotices.body.data.items.some((n) => n.title === 'CE workshop'));
  const archived = await call(env, 'POST', `/api/v1/notices/${deptNotice.body.data.id}/archive`, {
    body: {}, token: hodToken,
  });
  assert.equal(archived.status, 200);

  // Assignments
  const assignment = await call(env, 'POST', '/api/v1/assignments', {
    body: {
      title: 'Build a REST API', description: 'Implement CRUD', subjectId, classId,
      dueAt: new Date(Date.now() + 86400000).toISOString(), submissionEnabled: true,
    }, token: staff.token,
  });
  assert.equal(assignment.status, 200, JSON.stringify(assignment.body));
  const submitted = await call(env, 'POST', `/api/v1/assignments/${assignment.body.data.id}/submit`, {
    body: { note: 'Here is my submission' }, token: student.token,
  });
  assert.equal(submitted.status, 200, JSON.stringify(submitted.body));
  const subs = await call(env, 'GET', `/api/v1/assignments/${assignment.body.data.id}/submissions`, {
    token: staff.token,
  });
  assert.equal(subs.status, 200);
  const submission = subs.body.data.items[0];
  const graded = await call(env, 'POST', `/api/v1/submissions/${submission.id}/grade`, {
    body: { marks: 18, feedback: 'Well structured', status: 'reviewed' }, token: staff.token,
  });
  assert.equal(graded.status, 200, JSON.stringify(graded.body));
  const myAssignments = await call(env, 'GET', '/api/v1/assignments', { token: student.token });
  assert.equal(myAssignments.body.data.items[0].marks, 18);

  // Learning Hub
  const material = await call(env, 'POST', '/api/v1/learning/materials', {
    body: {
      title: 'Dart fundamentals', type: 'video_link',
      urlOrPath: 'https://example.edu/dart', departmentId: 'IT',
      subjectId, semesterId, licenseNote: 'Open educational resource',
    }, token: staff.token,
  });
  assert.equal(material.status, 200, JSON.stringify(material.body));
  const bookmarked = await call(env, 'POST', `/api/v1/learning/materials/${material.body.data.id}/bookmark`, {
    body: {}, token: student.token,
  });
  assert.equal(bookmarked.status, 200);
  const bookmarks = await call(env, 'GET', '/api/v1/learning/bookmarks', { token: student.token });
  assert.ok(bookmarks.body.data.items.some((m) => m.id === material.body.data.id));

  // Campus Map
  const location = await call(env, 'POST', '/api/v1/campus/map', {
    body: {
      building: 'Block A', roomNumber: 'A-204', floor: 2,
      departmentId: 'IT', facilityType: 'laboratory', description: 'Software lab',
    }, token: adminToken,
  });
  assert.equal(location.status, 200, JSON.stringify(location.body));
  const suggestion = await call(env, 'POST', `/api/v1/campus/map/${location.body.data.id}/suggest`, {
    body: { description: 'Software lab with 60 systems' }, token: staff.token,
  });
  assert.equal(suggestion.status, 200, JSON.stringify(suggestion.body));
  const map = await call(env, 'GET', '/api/v1/campus/map', { token: student.token });
  assert.equal(map.status, 200);
  const pendingSuggestion = map.body.data.items.find((l) => l.approvalStatus === 'pending');
  assert.ok(pendingSuggestion);
  const approvedSuggestion = await call(env, 'POST', `/api/v1/campus/map/${pendingSuggestion.id}/approve`, {
    body: {}, token: adminToken,
  });
  assert.equal(approvedSuggestion.status, 200, JSON.stringify(approvedSuggestion.body));

  // Complaints
  const complaint = await call(env, 'POST', '/api/v1/complaints', {
    body: {
      title: 'Lab projector not working', description: 'A-204 projector flickers',
      category: 'lab_equipment', location: 'A-204',
    }, token: student.token,
  });
  assert.equal(complaint.status, 200, JSON.stringify(complaint.body));
  const anon = await call(env, 'POST', '/api/v1/complaints', {
    body: {
      title: 'Cleanliness issue', description: 'Washroom needs attention',
      category: 'cleanliness', isAnonymous: true,
    }, token: student.token,
  });
  assert.equal(anon.status, 200, JSON.stringify(anon.body));
  assert.ok(anon.body.data.investigationToken, 'anonymous complaints need an investigation token');
  const updated = await call(env, 'POST', `/api/v1/complaints/${complaint.body.data.id}/status`, {
    body: { status: 'in_progress', resolutionNote: 'Technician assigned' }, token: hodToken,
  });
  assert.equal(updated.status, 200, JSON.stringify(updated.body));
  const history = await call(env, 'GET', `/api/v1/complaints/${complaint.body.data.id}/history`, {
    token: student.token,
  });
  assert.equal(history.status, 200);
  assert.ok((history.body.data.items ?? history.body.data).length >= 1);
});

test('Workflow 14–16: notifications, certificates, analytics, audit & file validation', async () => {
  const s = await setupCampus();
  const { env, adminToken, hodToken, student } = s;

  // Notifications
  const notifs = await call(env, 'GET', '/api/v1/notifications', { token: student.token });
  assert.equal(notifs.status, 200);
  assert.ok((notifs.body.data.items ?? []).length >= 1, 'registration approval created a notification');
  if ((notifs.body.data.items ?? []).length > 0) {
    const read = await call(env, 'POST', `/api/v1/notifications/${notifs.body.data.items[0].id}/read`, {
      body: {}, token: student.token,
    });
    assert.equal(read.status, 200);
  }
  const prefs = await call(env, 'POST', '/api/v1/notifications/preferences', {
    body: { preferences: { NOTICE_PUBLISHED: true, ATTENDANCE_MARKED: false } }, token: student.token,
  });
  assert.equal(prefs.status, 200, JSON.stringify(prefs.body));
  const broadcast = await call(env, 'POST', '/api/v1/notifications/broadcast', {
    body: { title: 'Emergency drill', body: 'Assemble at ground', eventType: 'EMERGENCY' },
    token: adminToken,
  });
  assert.equal(broadcast.status, 200, JSON.stringify(broadcast.body));

  // Certificates
  const cert = await call(env, 'POST', '/api/v1/certificates', {
    body: {
      studentUserId: student.user.id, title: 'Bonafide Certificate',
      issuingAuthority: 'SIOT Kharghar', issuedAt: '2026-12-22',
      verificationCode: 'SIOT-CERT-2026-0001', documentName: 'bonafide.pdf',
    }, token: adminToken,
  });
  assert.equal(cert.status, 200, JSON.stringify(cert.body));
  const myCerts = await call(env, 'GET', '/api/v1/certificates', { token: student.token });
  assert.ok(myCerts.body.data.items.some((c) => c.verificationCode === 'SIOT-CERT-2026-0001'));
  const verify = await call(env, 'GET', '/api/v1/certificates/verify/SIOT-CERT-2026-0001');
  assert.equal(verify.body.data.valid, true);
  const badVerify = await call(env, 'GET', '/api/v1/certificates/verify/NOT-REAL');
  assert.equal(badVerify.body.data.valid, false);

  // Analytics & audit (real counts)
  const analytics = await call(env, 'GET', '/api/v1/analytics/dashboard', { token: adminToken });
  assert.equal(analytics.status, 200, JSON.stringify(analytics.body));
  const audit = await call(env, 'GET', '/api/v1/analytics/audit-logs', { token: adminToken });
  assert.equal(audit.status, 200);
  assert.ok((audit.body.data.items ?? []).length >= 1);
  const studentAudit = await call(env, 'GET', '/api/v1/analytics/audit-logs', { token: student.token });
  assert.equal(studentAudit.status, 403);
  const settings = await call(env, 'POST', '/api/v1/analytics/settings', {
    body: { settings: { attendanceMinimumPercent: 75 } }, token: adminToken,
  });
  assert.equal(settings.status, 200, JSON.stringify(settings.body));
  const hodSettings = await call(env, 'GET', '/api/v1/analytics/settings', { token: hodToken });
  assert.equal(hodSettings.status, 403);

  // File upload validation (magic bytes)
  const badFile = Buffer.from('not a real pdf').toString('base64');
  const badUpload = await call(env, 'POST', '/api/v1/notices', {
    body: {
      title: 'Bad attachment', body: 'Should fail', category: 'general',
      attachmentFileName: 'fake.pdf', attachmentMimeType: 'application/pdf',
      attachmentBase64: badFile,
    }, token: adminToken,
  });
  assert.equal(badUpload.status, 400);
  const goodFile = Buffer.from('%PDF-1.4\n1 0 obj\n<<>>\nendobj\n%%EOF').toString('base64');
  const goodUpload = await call(env, 'POST', '/api/v1/notices', {
    body: {
      title: 'With attachment', body: 'Valid PDF', category: 'general',
      attachmentFileName: 'notice.pdf', attachmentMimeType: 'application/pdf',
      attachmentBase64: goodFile,
    }, token: adminToken,
  });
  assert.equal(goodUpload.status, 200, JSON.stringify(goodUpload.body));
  assert.ok(goodUpload.body.data.attachments.length >= 1);
  const key = goodUpload.body.data.attachments[0].storageKey;
  const download = await call(env, 'GET', `/api/v1/files/${key}`, { token: student.token });
  assert.equal(download.status, 200);
  assert.equal(download.body.data.mimeType, 'application/pdf');
});
