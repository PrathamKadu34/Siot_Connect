import { authenticate } from '../../services/authService.js';

/** Extracts and verifies the Bearer JWT; never reads role/department from request headers. */
export function actorFromRequest(req, config, repo) {
  const header = req.headers?.authorization || req.headers?.Authorization || '';
  const match = /^Bearer\s+(\S+)$/i.exec(header);
  if (!match) return null;
  return authenticate(match[1], config, repo);
}
