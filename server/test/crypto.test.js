import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import {
  hashPassword, verifyPassword, signJwt, verifyJwt, signQrToken, verifyQrToken, safeEqual,
} from '../src/core/crypto.js';
import { ErrorCode } from '../src/core/errors.js';

const secret = randomBytes(48).toString('hex');

test('password hash is salted, non-plaintext and verifies correctly', async () => {
  const hash = await hashPassword('Str0ng!P@ssword2026');
  assert.ok(hash.startsWith('scrypt$'));
  assert.ok(!hash.includes('Str0ng!P@ssword2026'));
  assert.equal(await verifyPassword('Str0ng!P@ssword2026', hash), true);
  assert.equal(await verifyPassword('Wrong!P@ssword2026', hash), false);

  const hash2 = await hashPassword('Str0ng!P@ssword2026');
  assert.notEqual(hash, hash2, 'each hash must use a unique salt');
});

test('JWT signature binds claims and rejects tampering', () => {
  const { token, claims } = signJwt({ sub: 'u1', role: 'student', departmentId: 'IT', tokenVersion: 1 }, secret);
  const verified = verifyJwt(token, secret);
  assert.equal(verified.sub, 'u1');
  assert.equal(verified.role, 'student');
  assert.equal(verified.departmentId, 'IT');
  assert.ok(verified.jti);

  const tampered = `${token.slice(0, -2)}AA`;
  assert.throws(() => verifyJwt(tampered, secret), (err) => err.code === ErrorCode.UNAUTHENTICATED);
  assert.throws(() => verifyJwt(token, randomBytes(48).toString('hex')), (err) => err.code === ErrorCode.UNAUTHENTICATED);
});

test('expired JWT is rejected', () => {
  const { token } = signJwt({ sub: 'u1', role: 'student' }, secret, { ttlSeconds: -1 });
  assert.throws(() => verifyJwt(token, secret), (err) => err.code === ErrorCode.TOKEN_EXPIRED);
});

test('signed QR token verifies expiry, department and tampering', () => {
  const now = Math.floor(Date.now() / 1000);
  const token = signQrToken({
    sessionId: 'ses_1', expiresAt: now + 60, departmentId: 'IT', nonce: 'abc123',
  }, secret);
  const decoded = verifyQrToken(token, secret, now + 10);
  assert.equal(decoded.sessionId, 'ses_1');
  assert.equal(decoded.departmentId, 'IT');

  assert.throws(() => verifyQrToken(token, secret, now + 61), (err) => err.code === ErrorCode.QR_EXPIRED);
  assert.throws(() => verifyQrToken(`${token.slice(0, -3)}XYZ`, secret, now), (err) => err.code === ErrorCode.QR_INVALID);
  assert.throws(() => verifyQrToken('forged.token.value', secret, now), (err) => err.code === ErrorCode.QR_INVALID);
});

test('safeEqual compares without length leakage', () => {
  assert.equal(safeEqual('secret', 'secret'), true);
  assert.equal(safeEqual('secret', 'secrex'), false);
  assert.equal(safeEqual('secret', 'short'), false);
});
