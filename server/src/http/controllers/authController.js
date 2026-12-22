import { Errors } from '../../core/errors.js';
import { actorFromRequest } from '../middleware/auth.js';
import {
  bootstrapPrincipal, changePassword, getMe, listUsers, login, logout,
} from '../../services/authService.js';

export function authController(ctx) {
  const { method, path, body, config, repo, ip } = ctx;

  if (method === 'POST' && path === '/api/v1/system/bootstrap') {
    return bootstrapPrincipal(body, config, repo, { ip });
  }

  if (method === 'POST' && path === '/api/v1/auth/login') {
    return login(body, config, repo, { ip });
  }

  if (method === 'GET' && path === '/api/v1/auth/me') {
    const actor = requireActor(ctx);
    return { user: getMe(actor, repo), scope: actor.role };
  }

  if (method === 'POST' && path === '/api/v1/auth/logout') {
    const actor = requireActor(ctx);
    return logout(actor, config, repo, { ip });
  }

  if (method === 'POST' && path === '/api/v1/auth/password/change') {
    const actor = requireActor(ctx);
    return changePassword(actor, body, config, repo, { ip });
  }

  if (method === 'GET' && path === '/api/v1/users') {
    const actor = requireActor(ctx);
    return { items: listUsers(actor, ctx.query?.departmentId, repo) };
  }

  throw Errors.notFound('Endpoint');
}

function requireActor(ctx) {
  const actor = actorFromRequest(ctx.req, ctx.config, ctx.repo);
  if (!actor) throw Errors.unauthenticated();
  return actor;
}
