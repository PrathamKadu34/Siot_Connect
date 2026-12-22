import {
  createHmac, randomBytes, scrypt as scryptCallback, timingSafeEqual,
} from 'node:crypto';
import { promisify } from 'node:util';
import { Errors } from './errors.js';

const scrypt = promisify(scryptCallback);
const SCRYPT_N = 16384;
const SCRYPT_R = 8;
const SCRYPT_P = 1;
const KEY_LENGTH = 64;

const b64url = (buf) => Buffer.from(buf).toString('base64url');
const fromB64url = (str) => Buffer.from(str, 'base64url');

export function randomId(prefix = '') {
  const id = randomBytes(16).toString('hex');
  return prefix ? `${prefix}_${id}` : id;
}

export function safeEqual(a, b) {
  const left = Buffer.from(String(a));
  const right = Buffer.from(String(b));
  if (left.length !== right.length) return false;
  return timingSafeEqual(left, right);
}

/** Memory-hard password hash: scrypt$N$r$p$salt$key (no plaintext ever stored). */
export async function hashPassword(password) {
  const salt = randomBytes(16);
  const derived = await scrypt(password, salt, KEY_LENGTH, { N: SCRYPT_N, r: SCRYPT_R, p: SCRYPT_P });
  return `scrypt$${SCRYPT_N}$${SCRYPT_R}$${SCRYPT_P}$${b64url(salt)}$${b64url(derived)}`;
}

export async function verifyPassword(password, storedHash) {
  if (typeof storedHash !== 'string') return false;
  const parts = storedHash.split('$');
  if (parts.length !== 6 || parts[0] !== 'scrypt') return false;
  const [, nStr, rStr, pStr, saltB64, keyB64] = parts;
  const N = Number(nStr);
  const r = Number(rStr);
  const p = Number(pStr);
  if (!Number.isInteger(N) || !Number.isInteger(r) || !Number.isInteger(p)) return false;
  if (N < 1024 || N > 1_048_576 || r < 1 || r > 32 || p < 1 || p > 16) return false;
  try {
    const salt = fromB64url(saltB64);
    const expected = fromB64url(keyB64);
    const derived = await scrypt(password, salt, expected.length, { N, r, p });
    return derived.length === expected.length && timingSafeEqual(derived, expected);
  } catch {
    return false;
  }
}

function hmac(secret, payload) {
  return createHmac('sha256', secret).update(payload).digest();
}

/** HS256 JWT with issuer, audience, jti and expiry (no external library needed). */
export function signJwt(payload, secret, { ttlSeconds = 900, issuer = 'siot-connect', audience = 'siot-connect-client' } = {}) {
  const now = Math.floor(Date.now() / 1000);
  const claims = {
    ...payload,
    iss: issuer,
    aud: audience,
    iat: now,
    exp: now + ttlSeconds,
    jti: payload.jti || randomId('jti'),
  };
  const header = b64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const body = b64url(JSON.stringify(claims));
  const signature = b64url(hmac(secret, `${header}.${body}`));
  return { token: `${header}.${body}.${signature}`, claims };
}

export function verifyJwt(token, secret, { issuer = 'siot-connect', audience = 'siot-connect-client' } = {}) {
  if (typeof token !== 'string') throw Errors.unauthenticated();
  const parts = token.split('.');
  if (parts.length !== 3) throw Errors.unauthenticated('Malformed token');
  const [headerB64, bodyB64, sigB64] = parts;
  const expected = hmac(secret, `${headerB64}.${bodyB64}`);
  const actual = fromB64url(sigB64);
  if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) {
    throw Errors.unauthenticated('Invalid token signature');
  }
  let header;
  let claims;
  try {
    header = JSON.parse(fromB64url(headerB64).toString('utf8'));
    claims = JSON.parse(fromB64url(bodyB64).toString('utf8'));
  } catch {
    throw Errors.unauthenticated('Malformed token payload');
  }
  if (header.alg !== 'HS256') throw Errors.unauthenticated('Unsupported signing algorithm');
  if (claims.iss !== issuer || claims.aud !== audience) throw Errors.unauthenticated('Invalid token issuer or audience');
  if (typeof claims.exp !== 'number' || claims.exp <= Math.floor(Date.now() / 1000)) {
    throw Errors.tokenExpired();
  }
  return claims;
}

/**
 * Signed attendance QR token.
 * Payload is bound to session, expiry, department and nonce; expiry is checked again
 * on the server at scan time (never trusted from the scanner/device clock).
 */
export function signQrToken({ sessionId, expiresAt, departmentId, nonce }, secret) {
  if (!sessionId || !Number.isFinite(expiresAt) || !departmentId || !nonce) {
    throw Errors.validation('Incomplete QR token payload');
  }
  const payload = b64url(JSON.stringify({ s: sessionId, e: expiresAt, d: departmentId, n: nonce }));
  const signature = b64url(hmac(secret, `SIOT-QR-v1.${payload}`));
  return `SIOT1.${payload}.${signature}`;
}

export function verifyQrToken(token, secret, nowSeconds = Math.floor(Date.now() / 1000)) {
  if (typeof token !== 'string') throw Errors.qrInvalid();
  const parts = token.split('.');
  if (parts.length !== 3 || parts[0] !== 'SIOT1') throw Errors.qrInvalid();
  const [, payloadB64, sigB64] = parts;
  const expected = hmac(secret, `SIOT-QR-v1.${payloadB64}`);
  const actual = fromB64url(sigB64);
  if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) {
    throw Errors.qrInvalid();
  }
  let data;
  try {
    data = JSON.parse(fromB64url(payloadB64).toString('utf8'));
  } catch {
    throw Errors.qrInvalid();
  }
  if (!data.s || !data.d || !data.n || !Number.isFinite(data.e)) throw Errors.qrInvalid();
  if (data.e <= nowSeconds) throw Errors.qrExpired();
  return { sessionId: data.s, expiresAt: data.e, departmentId: data.d, nonce: data.n };
}
