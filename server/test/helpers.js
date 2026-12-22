import { randomBytes } from 'node:crypto';
import { loadEnv } from '../src/config/env.js';
import { DevDataProvider } from '../src/core/store/devStore.js';
import { LocalFileStorage } from '../src/services/fileStorage.js';
import { handleRequest } from '../src/http/router.js';
import { routeTable } from '../src/http/routes.js';

export const testConfig = {
  ...loadEnv({ ...process.env, NODE_ENV: 'test' }),
  jwtSecret: randomBytes(48).toString('hex'),
  bootstrapToken: 'test-bootstrap-token-1234567890',
  jwtTtlSeconds: 3600,
};

export function newEnv() {
  return { repo: new DevDataProvider(), storage: new LocalFileStorage() };
}

let ipCounter = 0;
const nextIp = () => `10.1.1.${(ipCounter++ % 200) + 1}`;

export function call(env, method, url, { body = null, token = null, ip = nextIp() } = {}) {
  return handleRequest({
    method,
    url,
    headers: token ? { authorization: `Bearer ${token}` } : {},
    rawBody: body === null ? Buffer.alloc(0) : Buffer.from(JSON.stringify(body)),
    ip,
    config: testConfig,
    repo: env.repo,
    storage: env.storage,
  }, routeTable);
}

export const STRONG_PASSWORD = 'Str0ng!Campus2026';

export async function bootstrapAndLogin(env) {
  const boot = await call(env, 'POST', '/api/v1/system/bootstrap', {
    body: {
      bootstrapToken: testConfig.bootstrapToken,
      email: 'principal@siot.edu',
      fullName: 'Dr. Principal',
      password: STRONG_PASSWORD,
    },
  });
  if (boot.status !== 200) throw new Error(`bootstrap failed: ${JSON.stringify(boot.body)}`);
  const login = await call(env, 'POST', '/api/v1/auth/login', {
    body: { email: 'principal@siot.edu', password: STRONG_PASSWORD },
  });
  return { admin: boot.body.data.user, adminToken: login.body.data.token };
}

export async function seedInstitution(env) {
  const { admin, adminToken } = await bootstrapAndLogin(env);

  const hods = ['IT', 'CS', 'CE', 'ME', 'AE'].map((departmentId, i) => ({
    departmentId,
    fullName: `HOD ${departmentId}`,
    email: `hod.${departmentId.toLowerCase()}@siot.edu`,
    password: STRONG_PASSWORD,
  }));
  const provision = await call(env, 'POST', '/api/v1/system/hods', {
    body: { hods }, token: adminToken,
  });
  if (provision.status !== 200) throw new Error(`HOD provisioning failed: ${JSON.stringify(provision.body)}`);

  const pending = await call(env, 'GET', '/api/v1/approvals', { token: adminToken });
  const tokens = {};
  for (const req of pending.body.data.items ?? []) {
    const approved = await call(env, 'POST', `/api/v1/approvals/${req.id}/approve`, {
      body: {}, token: adminToken,
    });
    if (approved.status !== 200) throw new Error(`HOD approval failed: ${JSON.stringify(approved.body)}`);
    const login = await call(env, 'POST', '/api/v1/auth/login', {
      body: { email: req.email, password: STRONG_PASSWORD },
    });
    tokens[req.departmentId] = login.body.data.token;
  }

  return { admin, adminToken, hodTokens: tokens };
}

export async function registerAndApprove(env, { role, departmentId, email, fullName, enrollmentNumber, employeeCode, classId }, approverToken) {
  const reg = await call(env, 'POST', `/api/v1/auth/register/${role}`, {
    body: {
      fullName, email, password: STRONG_PASSWORD, departmentId,
      ...(enrollmentNumber ? { enrollmentNumber } : {}),
      ...(employeeCode ? { employeeCode } : {}),
      ...(classId ? { classId } : {}),
    },
  });
  if (reg.status !== 200) throw new Error(`register ${role} failed: ${JSON.stringify(reg.body)}`);
  const userId = reg.body.data.user?.id ?? reg.body.data.id;
  const approvals = await call(env, 'GET', '/api/v1/approvals', { token: approverToken });
  const item = (approvals.body.data.items ?? []).find((a) => a.email === email);
  if (!item) throw new Error(`approval request for ${email} not found`);
  const approved = await call(env, 'POST', `/api/v1/approvals/${item.id}/approve`, {
    body: {}, token: approverToken,
  });
  if (approved.status !== 200) throw new Error(`approval failed: ${JSON.stringify(approved.body)}`);
  const login = await call(env, 'POST', '/api/v1/auth/login', {
    body: { email, password: STRONG_PASSWORD },
  });
  return { userId, token: login.body.data.token, user: login.body.data.user };
}
