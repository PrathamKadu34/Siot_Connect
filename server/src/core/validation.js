import { Errors } from './errors.js';
import { isDepartmentCode } from './departments.js';

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const COMMON_PASSWORDS = new Set([
  'password', 'password123', '12345678', 'qwerty123', 'admin123', 'siot1234', 'welcome123',
]);

export function normalizeEmail(value) {
  return typeof value === 'string' ? value.trim().toLowerCase() : '';
}

export function validateEmail(value) {
  const email = normalizeEmail(value);
  if (!EMAIL_RE.test(email) || email.length > 254) {
    throw Errors.validation('A valid email address is required', ['email']);
  }
  return email;
}

/** Password policy: ≥12 chars, upper, lower, digit, symbol; not a common password. */
export function validatePassword(value) {
  if (typeof value !== 'string' || value.length < 12 || value.length > 128) {
    throw Errors.validation('Password must be 12–128 characters', ['password']);
  }
  if (!/[a-z]/.test(value) || !/[A-Z]/.test(value) || !/\d/.test(value) || !/[^A-Za-z0-9]/.test(value)) {
    throw Errors.validation('Password needs upper, lower, digit and symbol', ['password']);
  }
  if (COMMON_PASSWORDS.has(value.toLowerCase())) {
    throw Errors.validation('Password is too common', ['password']);
  }
  return value;
}

export function validateRequiredString(value, field, maxLength = 200) {
  if (typeof value !== 'string' || value.trim().length < 2 || value.trim().length > maxLength) {
    throw Errors.validation(`${field} is required (2–${maxLength} characters)`, [field]);
  }
  return value.trim();
}

export function validateDepartmentCode(value) {
  if (!isDepartmentCode(value)) {
    throw Errors.validation('Select a valid department', ['departmentId']);
  }
  return value;
}

export function assertPlainObject(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw Errors.validation('Request body must be a JSON object');
  }
  return value;
}

/** Strips client-supplied privilege/department fields so they can never influence auth. */
export function sanitizeAuthPayload(body) {
  const { email, password } = assertPlainObject(body);
  return { email: validateEmail(email), password: typeof password === 'string' ? password : '' };
}
