import { loadEnv } from '../../config/env.js';
import { DevDataProvider } from './devStore.js';

/**
 * Repository contract implemented by every data provider.
 * Services depend ONLY on these methods, so switching DATA_PROVIDER=dev → postgres
 * requires no change to services, controllers, or the Flutter client.
 *
 * Required methods:
 *   getMeta(), getBootstrapState(), completeBootstrap(principalRecord),
 *   findUserByEmail(email), findUserById(id), createUser(user), updateUser(id, patch),
 *   listUsers(scope, departmentFilter), revokeToken(jti, expiresAt), isTokenRevoked(jti),
 *   appendAudit(entry), listAudit(limit, scope),
 *   createAttendanceSession(session), getAttendanceSession(id)
 */
export function createRepository(config = loadEnv()) {
  switch (config.dataProvider) {
    case 'dev':
      return new DevDataProvider({ snapshotPath: config.devSnapshot });
    case 'postgres':
      // Activated in Phase 7 when DATABASE_URL and migrations are supplied.
      throw new Error('PostgreSQL provider is not yet activated; supply DATABASE_URL and run migrations in Phase 7');
    default:
      throw new Error(`Unknown DATA_PROVIDER: ${config.dataProvider}`);
  }
}
