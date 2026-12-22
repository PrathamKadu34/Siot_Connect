import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { loadEnv } from '../src/config/env.js';
import { DevDataProvider } from '../src/core/store/devStore.js';
import { handleRequest } from '../src/http/router.js';

const config = {
  ...loadEnv({ ...process.env, NODE_ENV: 'test' }),
  jwtSecret: randomBytes(48).toString('hex'),
  bootstrapToken: 'http-bootstrap-token',
  jwtTtlSeconds: 900,
};

function call(repo, { method = 'GET', url = '/', body = null, headers = {}, ip = '10.0.0.1' }) {
  return handleRequest({
    method,
    url,
    headers,
    rawBody: body === null ? Buffer.alloc(0) : Buffer.from(JSON.stringify(body)),
    ip,
    config,
    repo,
  });
}

test('health and meta endpoints expose institutional metadata', async () => {
  const repo = new DevDataProvider();
  const health = await call(repo, { url: '/health' });
  assert.equal(health.status, 200);
  assert.equal(health.body.data.status, 'ok');
  assert.equal(health.headers['X-Content-Type-Options'], 'nosniff');

  const meta = await call(repo, { url: '/api/v1/meta' });
  assert.equal(meta.status, 200);
  assert.equal(meta.body.data.departments.length, 5);
  assert.equal(meta.body.data.institution, 'Saraswati Institute of Technology, Kharghar');
});

test('protected endpoints reject missing or forged tokens', async () => {
  const repo = new DevDataProvider();
  for (const url of ['/api/v1/auth/me', '/api/v1/users', '/api/v1/auth/logout']) {
    const res = await call(repo, { url });
    assert.equal(res.status, 401);
    assert.equal(res.body.error.code, 'UNAUTHENTICATED');
  }
  const forged = await call(repo, { url: '/api/v1/auth/me', headers: { authorization: 'Bearer fake.jwt.token' } });
  assert.equal(forged.status, 401);
});

test('bootstrap → login → me → logout end-to-end through HTTP dispatcher', async () => {
  const repo = new DevDataProvider();
  const bootstrap = await call(repo, {
    method: 'POST',
    url: '/api/v1/system/bootstrap',
    body: {
      bootstrapToken: config.bootstrapToken,
      email: 'principal@siot.edu',
      fullName: 'Dr. Principal',
      password: 'Pr1ncipal!SIOT2026',
    },
  });
  assert.equal(bootstrap.status, 200);
  assert.equal(bootstrap.body.data.user.role, 'admin');

  const second = await call(repo, {
    method: 'POST',
    url: '/api/v1/system/bootstrap',
    body: {
      bootstrapToken: config.bootstrapToken,
      email: 'principal2@siot.edu',
      fullName: 'Other',
      password: 'Pr1ncipal!SIOT2026',
    },
  });
  assert.equal(second.status, 409);
  assert.equal(second.body.error.code, 'BOOTSTRAP_DISABLED');

  const login = await call(repo, {
    method: 'POST',
    url: '/api/v1/auth/login',
    body: { email: 'principal@siot.edu', password: 'Pr1ncipal!SIOT2026' },
    ip: '10.0.0.9',
  });
  assert.equal(login.status, 200);
  const token = login.body.data.token;
  const authHeader = { authorization: `Bearer ${token}` };

  const me = await call(repo, { url: '/api/v1/auth/me', headers: authHeader });
  assert.equal(me.status, 200);
  assert.equal(me.body.data.user.email, 'principal@siot.edu');
  assert.equal('passwordHash' in me.body.data.user, false);

  const list = await call(repo, { url: '/api/v1/users', headers: authHeader });
  assert.equal(list.status, 200);
  assert.equal(list.body.data.items.length, 1);

  const logout = await call(repo, { method: 'POST', url: '/api/v1/auth/logout', headers: authHeader });
  assert.equal(logout.status, 200);

  const afterLogout = await call(repo, { url: '/api/v1/auth/me', headers: authHeader });
  assert.equal(afterLogout.status, 401);
  assert.equal(afterLogout.body.error.code, 'TOKEN_REVOKED');
});

test('malformed JSON and unknown endpoints return structured errors', async () => {
  const repo = new DevDataProvider();
  const badJson = await handleRequest({
    method: 'POST', url: '/api/v1/auth/login', rawBody: Buffer.from('{bad'),
    ip: '10.0.0.2', config, repo,
  });
  assert.equal(badJson.status, 400);
  assert.equal(badJson.body.error.code, 'VALIDATION_ERROR');

  const unknown = await call(repo, { url: '/does-not-exist' });
  assert.equal(unknown.status, 404);
  assert.equal(unknown.body.error.code, 'NOT_FOUND');

  // Unknown protected API paths must not be enumerable without authentication.
  const hidden = await call(repo, { url: '/api/v1/does-not-exist' });
  assert.equal(hidden.status, 401);
});

test('login endpoint applies per-IP rate limiting', async () => {
  const repo = new DevDataProvider();
  let last;
  for (let i = 0; i < 10; i++) {
    last = await call(repo, {
      method: 'POST', url: '/api/v1/auth/login',
      body: { email: 'none@siot.edu', password: 'Wrong!Password123' },
      ip: '192.168.50.50',
    });
  }
  assert.equal(last.status, 401);
  const limited = await call(repo, {
    method: 'POST', url: '/api/v1/auth/login',
    body: { email: 'none@siot.edu', password: 'Wrong!Password123' },
    ip: '192.168.50.50',
  });
  assert.equal(limited.status, 429);
  assert.equal(limited.body.error.code, 'RATE_LIMITED');
});
