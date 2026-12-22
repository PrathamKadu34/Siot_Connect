import { Errors } from '../core/errors.js';
import { assertInScope, requirePermission, scopeFor } from '../core/permissions.js';
import * as auth from '../services/authService.js';
import * as registration from '../services/registrationService.js';
import * as academic from '../services/academicService.js';
import * as attendance from '../services/attendanceService.js';
import * as notices from '../services/noticeService.js';
import * as assignments from '../services/assignmentService.js';
import * as learning from '../services/learningService.js';
import * as campusMap from '../services/campusMapService.js';
import * as complaints from '../services/complaintService.js';
import * as notifications from '../services/notificationService.js';
import * as certificates from '../services/certificateService.js';
import * as analytics from '../services/analyticsService.js';
import { audit } from '../services/helpers.js';

const h = (fn) => (ctx, repo, storage) => fn(ctx, repo, storage);

/** Secure file download: scope is checked against attachment ownership before reading bytes. */
function downloadFile(ctx, repo, storage) {
  const key = ctx.params.key;
  const attachments = repo.list('attachments', (a) => a.storageKey === key);
  if (attachments.length === 0) throw Errors.notFound('File');
  const attachment = attachments[0];
  const scope = scopeFor(ctx.actor);
  if (scope.mode !== 'global' && attachment.departmentId &&
      attachment.departmentId !== scope.departmentId) {
    throw Errors.crossDepartment();
  }
  if (scope.mode === 'self' && attachment.uploadedBy && attachment.uploadedBy !== scope.userId) {
    throw Errors.forbidden('You may only download files shared with your account');
  }
  const file = storage.read(key);
  audit(repo, {
    action: 'FILE_DOWNLOADED',
    actorUserId: ctx.actor.id,
    departmentId: ctx.actor.departmentId,
    entityType: 'attachment',
    entityId: key,
    ipAddress: ctx.ip,
  });
  return {
    fileName: attachment.fileName,
    mimeType: file.mimeType,
    sizeBytes: file.bytes.length,
    base64: file.bytes.toString('base64'),
  };
}

/** Route definitions: path, HTTP method(s), public flag, handler(ctx, repo, storage). */
export const routeTable = [
  // ---- System & foundation auth ----
  { path: '/health', method: 'GET', public: true, handler: () => ({
    status: 'ok', service: 'siot-connect-2-api', version: '2.0.0',
    timestamp: new Date().toISOString(),
  }) },
  { path: '/api/v1/meta', method: 'GET', public: true, handler: (ctx, repo) => repo.getMeta() },
  { path: '/api/v1/system/bootstrap', method: 'POST', public: true,
    handler: h((ctx, repo) => auth.bootstrapPrincipal(ctx.body, ctx.config, repo, { ip: ctx.ip })) },
  { path: '/api/v1/auth/login', method: 'POST', public: true,
    handler: h((ctx, repo) => auth.login(ctx.body, ctx.config, repo, { ip: ctx.ip })) },
  { path: '/api/v1/auth/me', method: 'GET',
    handler: h((ctx, repo) => ({ user: auth.getMe(ctx.actor, repo), scope: ctx.actor.role })) },
  { path: '/api/v1/auth/logout', method: 'POST',
    handler: h((ctx, repo) => auth.logout(ctx.actor, ctx.config, repo, { ip: ctx.ip })) },
  { path: '/api/v1/auth/password/change', method: 'POST',
    handler: h((ctx, repo) => auth.changePassword(ctx.actor, ctx.body, ctx.config, repo, { ip: ctx.ip })) },
  { path: '/api/v1/users', method: 'GET',
    handler: h((ctx, repo) => ({ items: auth.listUsers(ctx.actor, ctx.query.departmentId, repo) })) },

  // ---- Phase 2: Registration, approvals & provisioning ----
  { path: '/api/v1/auth/register/:role', method: 'POST', public: true,
    handler: h(registration.register) },
  { path: '/api/v1/approvals', method: 'GET', handler: h(registration.pendingApprovals) },
  { path: '/api/v1/approvals/:id/approve', method: 'POST', handler: h(registration.approve) },
  { path: '/api/v1/approvals/:id/reject', method: 'POST', handler: h(registration.reject) },
  { path: '/api/v1/users/:id/status', method: ['POST', 'PATCH'], handler: h(registration.setAccountStatus) },
  { path: '/api/v1/system/hods', method: 'POST', handler: h(registration.provisionHods) },

  // ---- Phase 3: Academic management ----
  { path: '/api/v1/academic/years', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? academic.listAcademicYears(ctx, repo)
      : academic.createAcademicYear(ctx, repo)) },
  { path: '/api/v1/academic/semesters', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? academic.listSemesters(ctx, repo)
      : academic.createSemester(ctx, repo)) },
  { path: '/api/v1/academic/classes', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? academic.listClasses(ctx, repo)
      : academic.createClass(ctx, repo)) },
  { path: '/api/v1/academic/subjects', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? academic.listSubjects(ctx, repo)
      : academic.createSubject(ctx, repo)) },
  { path: '/api/v1/academic/timetables', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? academic.listTimetables(ctx, repo)
      : academic.createTimetable(ctx, repo)) },
  { path: '/api/v1/academic/assignments', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? academic.listFacultyAssignments(ctx, repo)
      : academic.createFacultyAssignment(ctx, repo)) },
  { path: '/api/v1/academic/performance', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? academic.listPerformance(ctx, repo)
      : academic.upsertPerformance(ctx, repo)) },

  // ---- Phase 4: QR attendance ----
  { path: '/api/v1/attendance/sessions', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? attendance.listSessions(ctx, repo)
      : attendance.createSession(ctx, repo)) },
  { path: '/api/v1/attendance/sessions/:id/qr', method: 'GET', handler: h(attendance.getSessionQr) },
  { path: '/api/v1/attendance/scan', method: 'POST', handler: h(attendance.scanQr) },
  { path: '/api/v1/attendance/records', method: 'GET', handler: h(attendance.listRecords) },
  { path: '/api/v1/attendance/records/:id/correct', method: ['POST', 'PATCH'],
    handler: h(attendance.correctRecord) },
  { path: '/api/v1/attendance/report', method: 'GET', handler: h(attendance.attendanceReport) },

  // ---- Phase 5: Notices, assignments, learning hub, campus map, complaints ----
  { path: '/api/v1/notices', method: ['GET', 'POST'],
    handler: h((ctx, repo, storage) => ctx.method === 'GET'
      ? notices.listNotices(ctx, repo)
      : notices.createNotice(ctx, repo, storage)) },
  { path: '/api/v1/notices/:id', method: ['POST', 'PATCH'],
    handler: h(notices.updateNotice) },
  { path: '/api/v1/notices/:id/archive', method: 'POST', handler: h(notices.deleteNotice) },

  { path: '/api/v1/assignments', method: ['GET', 'POST'],
    handler: h((ctx, repo, storage) => ctx.method === 'GET'
      ? assignments.listAssignments(ctx, repo)
      : assignments.createAssignment(ctx, repo, storage)) },
  { path: '/api/v1/assignments/:id', method: ['POST', 'PATCH'],
    handler: h(assignments.updateAssignment) },
  { path: '/api/v1/assignments/:id/submit', method: 'POST',
    handler: h((ctx, repo, storage) => assignments.submitAssignment(ctx, repo, storage)) },
  { path: '/api/v1/assignments/:id/submissions', method: 'GET',
    handler: h(assignments.listSubmissions) },
  { path: '/api/v1/submissions/:id/grade', method: 'POST', handler: h(assignments.gradeSubmission) },

  { path: '/api/v1/learning/materials', method: ['GET', 'POST'],
    handler: h((ctx, repo, storage) => ctx.method === 'GET'
      ? learning.listMaterials(ctx, repo)
      : learning.uploadMaterial(ctx, repo, storage)) },
  { path: '/api/v1/learning/materials/:id', method: ['POST', 'PATCH'],
    handler: h(learning.updateMaterial) },
  { path: '/api/v1/learning/materials/:id/bookmark', method: 'POST',
    handler: h(learning.toggleBookmark) },
  { path: '/api/v1/learning/bookmarks', method: 'GET',
    handler: h((ctx, repo) => learning.listMaterials(
      { ...ctx, query: { ...ctx.query, bookmarked: 'true' } }, repo,
    )) },
  { path: '/api/v1/learning/recent', method: 'GET', handler: h(learning.recentMaterials) },

  { path: '/api/v1/campus/map', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? campusMap.listLocations(ctx, repo)
      : campusMap.createLocation(ctx, repo)) },
  { path: '/api/v1/campus/map/:id/suggest', method: 'POST',
    handler: h(campusMap.suggestLocationEdit) },
  { path: '/api/v1/campus/map/:id/approve', method: 'POST',
    handler: h(campusMap.approveLocation) },
  { path: '/api/v1/campus/map/:id', method: 'DELETE', handler: h(campusMap.deleteLocation) },

  { path: '/api/v1/complaints', method: ['GET', 'POST'],
    handler: h((ctx, repo, storage) => ctx.method === 'GET'
      ? complaints.listComplaints(ctx, repo)
      : complaints.submitComplaint(ctx, repo, storage)) },
  { path: '/api/v1/complaints/:id/status', method: ['POST', 'PATCH'],
    handler: h(complaints.updateComplaintStatus) },
  { path: '/api/v1/complaints/:id/history', method: 'GET',
    handler: h(complaints.complaintHistory) },

  // ---- Phase 6: Notifications, certificates, analytics, offline files ----
  { path: '/api/v1/notifications', method: 'GET', handler: h(notifications.listNotifications) },
  { path: '/api/v1/notifications/read-all', method: 'POST',
    handler: h(notifications.markAllRead) },
  { path: '/api/v1/notifications/preferences', method: ['GET', 'POST', 'PUT'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? notifications.getPreferences(ctx, repo)
      : notifications.updatePreferences(ctx, repo)) },
  { path: '/api/v1/notifications/:id/read', method: 'POST',
    handler: h(notifications.markRead) },
  { path: '/api/v1/notifications/broadcast', method: 'POST',
    handler: h(notifications.broadcast) },

  { path: '/api/v1/certificates', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? certificates.listCertificates(ctx, repo)
      : certificates.issueCertificate(ctx, repo)) },
  { path: '/api/v1/certificates/verify/:code', method: 'GET', public: true,
    handler: h(certificates.verifyCertificate) },
  { path: '/api/v1/certificates/:id/download', method: 'GET',
    handler: h((ctx, repo) => {
      const cert = repo.findById('certificates', ctx.params.id);
      if (!cert) throw Errors.notFound('Certificate');
      assertInScope(ctx.actor, cert);
      return {
        id: cert.id, title: cert.title, verificationCode: cert.verificationCode,
        documentName: cert.documentName,
        message: 'Use the verification code to confirm authenticity with the issuing authority.',
      };
    }) },

  { path: '/api/v1/analytics/dashboard', method: 'GET', handler: h(analytics.dashboardAnalytics) },
  { path: '/api/v1/analytics/audit-logs', method: 'GET', handler: h(analytics.auditLogs) },
  { path: '/api/v1/analytics/activity', method: 'GET', handler: h(analytics.activityMonitor) },
  { path: '/api/v1/analytics/settings', method: ['GET', 'POST'],
    handler: h((ctx, repo) => ctx.method === 'GET'
      ? analytics.systemSettings(ctx, repo)
      : analytics.updateSystemSettings(ctx, repo)) },
  { path: '/api/v1/files/:key', method: 'GET', handler: h(downloadFile) },
];
