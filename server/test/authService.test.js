import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { loadEnv } from '../src/config/env.js';
import { DevDataProvider } from '../src/core/store/devStore.js';
import { ErrorCode } from '../src/core/errors.js';
import {
  authenticate, bootstrapPrincipal, changePassword, login, logout,
} from '../src/services/authService.js';

const config = {
  ...loadEnv({ ...process.env, NODE_ENV: 'test' }),
  jwtSecret: randomBytes(48).toString('hex'),
  bootstrapToken: 'one-time-bootstrap-secret-for-test',
  jwtTtlSeconds: 900,
};

const principalPayload = {
  bootstrapToken: config.bootstrapToken,
  email: 'Principal@SIOT.edu',
  fullName: 'Dr. Principal',
  password: 'Pr1ncipal!SIOT2026',
};

async function initialized() {
  const repo = new DevDataProvider();
  await bootstrapPrincipal(principalPayload, config, repo);
  return repo;
}

test('bootstrap creates exactly one active admin with hashed password', async () => {
  const repo = new DevDataProvider();
  const result = await bootstrapPrincipal(principalPayload, config, repo);
  assert.equal(result.user.role, 'admin');
  assert.equal(result.user.departmentId, null);
  assert.equal(result.user.status, 'active');
  assert.equal(result.user.email, 'principal@siot.edu');
  assert.equal('passwordHash' in result.user, false);
  assert.ok(repo.state.users[0].passwordHash.startsWith('scrypt$'));

  await assert.rejects(
    () => bootstrapPrincipal(principalPayload, config, repo),
    (err) => err.code === ErrorCode.BOOTSTRAP_DISABLED,
  );
  assert.equal(repo.state.users.filter((u) => u.role === 'admin').length, 1);
});

test('bootstrap rejects invalid token and weak passwords', async () => {
  const repo = new DevDataProvider();
  await assert.rejects(
    () => bootstrapPrincipal({ ...principalPayload, bootstrapToken: 'wrong' }, config, repo),
    (err) => err.code === ErrorCode.BOOTSTRAP_INVALID_TOKEN,
  );
  await assert.rejects(
    () => bootstrapPrincipal({ ...principalPayload, password: 'weak' }, config, repo),
    (err) => err.code === ErrorCode.VALIDATION_ERROR,
  );
  assert.equal(repo.getBootstrapState(), false);
});

test('login issues JWT, me returns actor, logout revokes session', async () => {
  const repo = await initialized();
  const result = await login(
    { email: 'principal@siot.edu', password: principalPayload.password }, config, repo,
  );
  assert.ok(result.token);
  assert.equal(result.user.role, 'admin');

  const actor = authenticate(result.token, config, repo);
  assert.equal(actor.role, 'admin');
  assert.equal(actor.departmentId, null);

  await assert.rejects(
    () => login({ email: 'principal@siot.edu', password: 'Wrong!Password123' }, config, repo),
    (err) => err.code === ErrorCode.INVALID_CREDENTIALS,
  );
  await assert.rejects(
    () => login({ email: 'nobody@siot.edu', password: 'Wrong!Password123' }, config, repo),
    (err) => err.code === ErrorCode.INVALID_CREDENTIALS,
  );

  logout(actor, config, repo);
  assert.throws(() => authenticate(result.token, config, repo), (err) => err.code === ErrorCode.TOKEN_REVOKED);
});

test('password change invalidates existing sessions', async () => {
  const repo = await initialized();
  const { token } = await login(
    { email: 'principal@siot.edu', password: principalPayload.password }, config, repo,
  );
  const actor = authenticate(token, config, repo);
  const response = await changePassword(
    actor,
    { currentPassword: principalPayload.password, newPassword: 'N3w!Principal2026' },
    config,
    repo,
  );
  assert.equal(response.requireReauth, true);
  assert.throws(() => authenticate(token, config, repo), (err) => err.code === ErrorCode.TOKEN_REVOKED);

  const relogin = await login(
    { email: 'principal@siot.edu', password: 'N3w!Principal2026' }, config, repo,
  );
  assert.equal(authenticate(relogin.token, config, repo).role, 'admin');
});

test('suspended account cannot log in or use an existing token', async () => {
  const repo = await initialized();
  const { token } = await login(
    { email: 'principal@siot.edu', password: principalPayload.password }, config, repo,
  );
  const actor = authenticate(token, config, repo);
  repo.updateUser(actor.id, { status: 'suspended' });
  assert.throws(() => authenticate(token, config, repo), (err) => err.code === ErrorCode.ACCOUNT_NOT_ACTIVE);
  await assert.rejects(
    () => login({ email: 'principal@siot.edu', password: principalPayload.password }, config, repo),
    (err) => err.code === ErrorCode.ACCOUNT_NOT_ACTIVE,
  );
});
