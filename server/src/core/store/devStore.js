import { existsSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { INSTITUTION_NAME, DEPARTMENTS } from '../departments.js';
import { scopeWhere } from '../permissions.js';
import { Errors } from '../errors.js';

const COLLECTION_NAMES = [
  'attendanceSessions', 'attendanceRecords', 'notices', 'attachments',
  'assignments', 'submissions', 'materials', 'bookmarks', 'recentlyViewed',
  'campusLocations', 'complaints', 'notifications', 'notificationPreferences',
  'certificates', 'academicYears', 'semesters', 'classes', 'subjects',
  'facultyAssignments', 'timetables', 'performanceRecords', 'storedFiles',
  'passwordResetTokens', 'refreshTokens', 'auditLogs',
];

const DEFAULT_STATE = () => ({
  bootstrapCompleted: false,
  users: [],
  revokedTokens: {},
  auditLogs: [],
  ...Object.fromEntries(COLLECTION_NAMES.map((name) => [name, []])),
});

/**
 * Development data provider.
 * Holds institutional metadata only — never hardcoded accounts or passwords.
 * Implements the same repository contract that PostgresDataProvider will implement.
 */
export class DevDataProvider {
  constructor({ snapshotPath = '' } = {}) {
    this.snapshotPath = snapshotPath;
    this.state = DEFAULT_STATE();
    this._loadSnapshot();
  }

  _loadSnapshot() {
    if (!this.snapshotPath || !existsSync(this.snapshotPath)) return;
    try {
      const parsed = JSON.parse(readFileSync(this.snapshotPath, 'utf8'));
      if (parsed && typeof parsed === 'object') {
        this.state = { ...DEFAULT_STATE(), ...parsed };
      }
    } catch {
      // Ignore corrupt dev snapshots rather than starting with partial state.
    }
  }

  _persist() {
    if (!this.snapshotPath) return;
    mkdirSync(dirname(this.snapshotPath), { recursive: true });
    writeFileSync(this.snapshotPath, JSON.stringify(this.state, null, 2), { encoding: 'utf8' });
  }

  // ---- Generic collection primitives used by all Phase 2–6 services ----

  _collection(name) {
    if (!Array.isArray(this.state[name])) {
      this.state[name] = [];
    }
    return this.state[name];
  }

  insert(collection, item) {
    const rows = this._collection(collection);
    rows.push({ ...item });
    this._persist();
    return { ...item };
  }

  find(collection, predicate) {
    const row = this._collection(collection).find(predicate);
    return row ? { ...row } : null;
  }

  findById(collection, id, idField = 'id') {
    const row = this._collection(collection).find((item) => item[idField] === id);
    return row ? { ...row } : null;
  }

  list(collection, predicate = () => true) {
    return this._collection(collection).filter(predicate).map((item) => ({ ...item }));
  }

  update(collection, id, patch, idField = 'id') {
    const rows = this._collection(collection);
    const index = rows.findIndex((item) => item[idField] === id);
    if (index < 0) throw Errors.notFound(collection);
    rows[index] = { ...rows[index], ...patch };
    this._persist();
    return { ...rows[index] };
  }

  remove(collection, id, idField = 'id') {
    const rows = this._collection(collection);
    const index = rows.findIndex((item) => item[idField] === id);
    if (index < 0) throw Errors.notFound(collection);
    const [deleted] = rows.splice(index, 1);
    this._persist();
    return { ...deleted };
  }

  assertUnique(collection, predicate, message) {
    if (this._collection(collection).some(predicate)) {
      throw Errors.conflict(message);
    }
  }

  // ---- Institutional metadata & bootstrap ----

  getMeta() {
    return {
      institution: INSTITUTION_NAME,
      departments: DEPARTMENTS,
      version: '2.0.0',
      phase: 'complete',
      dataProvider: 'dev',
    };
  }

  getBootstrapState() {
    return this.state.bootstrapCompleted;
  }

  /** One-time, synchronous check-and-set to prevent duplicate Principal creation. */
  completeBootstrap(principalRecord) {
    if (this.state.bootstrapCompleted) throw Errors.bootstrapDisabled();
    if (this.state.users.some((u) => u.role === 'admin')) throw Errors.bootstrapDisabled();
    this.state.users.push({ ...principalRecord });
    this.state.bootstrapCompleted = true;
    this._persist();
    return { ...principalRecord };
  }

  // ---- Users & sessions ----

  findUserByEmail(email) {
    return this.state.users.find((u) => u.email === email) || null;
  }

  findUserById(id) {
    return this.state.users.find((u) => u.id === id) || null;
  }

  createUser(user) {
    if (this.findUserByEmail(user.email)) throw Errors.conflict('Email is already registered');
    if (user.role === 'admin' && this.state.users.some((u) => u.role === 'admin')) {
      throw Errors.bootstrapDisabled();
    }
    this.state.users.push({ ...user });
    this._persist();
    return { ...user };
  }

  updateUser(id, patch) {
    const index = this.state.users.findIndex((u) => u.id === id);
    if (index < 0) throw Errors.notFound('User');
    this.state.users[index] = { ...this.state.users[index], ...patch };
    this._persist();
    return { ...this.state.users[index] };
  }

  listUsers(scope, requestedDepartmentId = null) {
    const { clause, params } = scopeWhere(scope, requestedDepartmentId);
    if (clause !== '1 = 1' && clause !== 'department_id = ?') {
      throw Errors.forbidden('Unsupported user listing scope in dev provider');
    }
    const matches = clause === '1 = 1'
      ? this.state.users
      : this.state.users.filter((u) => u.departmentId === params[0]);
    return matches.map((u) => ({ ...u }));
  }

  revokeToken(jti, expiresAt) {
    this.state.revokedTokens[jti] = expiresAt;
    this._persist();
  }

  isTokenRevoked(jti) {
    return Object.hasOwn(this.state.revokedTokens, jti);
  }

  appendAudit(entry) {
    return this.insert('auditLogs', entry);
  }

  listAudit(limit = 100, scope = null) {
    const entries = scope && scope.mode !== 'global'
      ? this.list('auditLogs', (e) => e.departmentId === scope.departmentId)
      : this.list('auditLogs');
    return entries.slice(-limit).reverse();
  }

  // ---- Backward-compatible attendance session helpers ----

  createAttendanceSession(session) {
    return this.insert('attendanceSessions', session);
  }

  getAttendanceSession(id) {
    return this.findById('attendanceSessions', id);
  }
}
