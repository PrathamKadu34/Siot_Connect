import { handleRequest } from './router.js';
import { routeTable } from './routes.js';

/**
 * Express production adapter.
 * Shares the exact same framework-agnostic router/services as the dev adapter.
 * Requires `npm install` (see package.json).
 */
export async function createExpressApp(config, repo, storage) {
  const [{ default: express }, { default: cors }, { default: helmet }] = await Promise.all([
    import('express'),
    import('cors'),
    import('helmet'),
  ]);
  const app = express();
  app.disable('x-powered-by');
  app.use(helmet());
  app.use(cors({ origin: config.isProduction ? false : true }));
  app.use(express.json({ limit: '2mb' }));

  app.all('*', async (req, res, next) => {
    try {
      const result = await handleRequest({
        method: req.method,
        url: req.originalUrl,
        headers: req.headers,
        rawBody: Buffer.isBuffer(req.body) ? req.body : Buffer.from(JSON.stringify(req.body ?? {})),
        ip: req.ip || req.socket.remoteAddress,
        config,
        repo,
        storage,
      }, routeTable);
      res.status(result.status).set(result.headers).json(result.body);
    } catch (error) {
      next(error);
    }
  });
  return app;
}
