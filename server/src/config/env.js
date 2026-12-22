import { randomBytes } from 'node:crypto';

/**
 * Reads runtime configuration from the environment.
 * No production secret is ever defaulted in source code.
 */
export function loadEnv(env = process.env) {
  const isProduction = env.NODE_ENV === 'production';
  let jwtSecret = env.JWT_SECRET?.trim() || '';

  if (isProduction && jwtSecret.length < 32) {
    throw new Error('JWT_SECRET must be set to at least 32 characters in production');
  }
  // Development-only ephemeral secret so local runs work without a .env file.
  if (!jwtSecret) {
    jwtSecret = randomBytes(48).toString('hex');
  }

  return {
    port: Number.parseInt(env.PORT || '3000', 10),
    nodeEnv: env.NODE_ENV || 'development',
    isProduction,
    jwtSecret,
    jwtIssuer: env.JWT_ISSUER || 'siot-connect',
    jwtAudience: env.JWT_AUDIENCE || 'siot-connect-client',
    jwtTtlSeconds: Number.parseInt(env.JWT_TTL_SECONDS || '900', 10),
    bootstrapToken: env.BOOTSTRAP_TOKEN?.trim() || '',
    dataProvider: env.DATA_PROVIDER || 'dev',
    databaseUrl: env.DATABASE_URL || '',
    devSnapshot: env.SIOT_DEV_SNAPSHOT || '',
    adapter: env.HTTP_ADAPTER || 'auto',
  };
}
