import { AppError, ErrorCode, Errors } from '../core/errors.js';
import { actorFromRequest } from './middleware/auth.js';
import { createRateLimiter } from './middleware/rateLimit.js';
import { routeTable as defaultRoutes } from './routes.js';

const MAX_BODY_BYTES = 2 * 1024 * 1024;
const loginLimiter = createRateLimiter({ windowMs: 15 * 60_000, max: 10 });
const registerLimiter = createRateLimiter({ windowMs: 60 * 60_000, max: 5 });
const scanLimiter = createRateLimiter({ windowMs: 60_000, max: 60 });
const generalLimiter = createRateLimiter({ windowMs: 60_000, max: 240 });

const SECURITY_HEADERS = Object.freeze({
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'no-referrer',
  'Cache-Control': 'no-store',
});

function parseJsonBody(rawBody) {
  if (!rawBody || rawBody.length === 0) return {};
  if (rawBody.length > MAX_BODY_BYTES) throw Errors.validation('Request body too large');
  try {
    return JSON.parse(rawBody.toString('utf8'));
  } catch {
    throw Errors.validation('Malformed JSON body');
  }
}

export function matchRoute(method, path, routes) {
  const parts = path.split('/').filter(Boolean);
  for (const route of routes) {
    const methods = Array.isArray(route.method) ? route.method : [route.method];
    if (!methods.includes(method)) continue;
    const patternParts = route.path.split('/').filter(Boolean);
    if (patternParts.length !== parts.length) continue;
    const params = {};
    let ok = true;
    for (let i = 0; i < patternParts.length; i++) {
      const p = patternParts[i];
      if (p.startsWith(':')) {
        params[p.slice(1)] = decodeURIComponent(parts[i]);
      } else if (p !== parts[i]) {
        ok = false;
        break;
      }
    }
    if (ok) return { route, params };
  }
  return null;
}

/**
 * Framework-agnostic async request dispatcher shared by the zero-dependency dev
 * adapter and the Express production adapter. All auth/authz happens server-side.
 */
export async function handleRequest(input, routeTable = defaultRoutes) {
  const { config, repo, storage } = input;
  const method = (input.method || 'GET').toUpperCase();
  const url = new URL(input.url || '/', 'http://localhost');
  const path = url.pathname.replace(/\/+$/, '') || '/';
  const req = { headers: input.headers || {} };
  const ip = input.ip || '127.0.0.1';

  try {
    const matched = matchRoute(method, path, routeTable);
    const rateKey = `${ip}:${path}`;
    if (path === '/api/v1/auth/login') loginLimiter(rateKey);
    else if (path.startsWith('/api/v1/auth/register/')) registerLimiter(rateKey);
    else if (path === '/api/v1/attendance/scan') scanLimiter(`${input.actorId || ip}:scan`);
    else generalLimiter(rateKey);

    const isPublic = matched?.route.public === true;
    const actor = isPublic ? null : actorFromRequest(req, config, repo);
    if (!isPublic && !actor) throw Errors.unauthenticated();

    if (!matched) {
      // Authenticated callers get 404; unauthenticated callers already got 401.
      throw Errors.notFound('Endpoint');
    }

    const ctx = {
      method,
      path,
      params: matched.params,
      query: Object.fromEntries(url.searchParams.entries()),
      headers: req.headers,
      body: parseJsonBody(input.rawBody),
      req,
      config,
      repo,
      storage,
      actor,
      ip,
    };

    const data = await matched.route.handler(ctx, repo, storage);
    return {
      status: matched.route.status || 200,
      headers: { ...SECURITY_HEADERS, 'Content-Type': 'application/json; charset=utf-8' },
      body: { data, meta: { timestamp: new Date().toISOString() } },
    };
  } catch (error) {
    const isAppError = error instanceof AppError;
    if (!isAppError && config.isProduction) console.error('[SIOT] Unhandled error:', error);
    const appError = isAppError
      ? error
      : new AppError(ErrorCode.INTERNAL_ERROR, 'Internal server error', 500);
    return {
      status: appError.status,
      headers: { ...SECURITY_HEADERS, 'Content-Type': 'application/json; charset=utf-8' },
      body: {
        error: {
          code: appError.code,
          message: appError.message,
          ...(appError.details ? { details: appError.details } : {}),
        },
      },
    };
  }
}
