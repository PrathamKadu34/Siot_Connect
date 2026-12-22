import { createServer } from 'node:http';
import { loadEnv } from '../config/env.js';
import { createRepository } from '../core/store/repository.js';
import { LocalFileStorage } from '../services/fileStorage.js';
import { handleRequest } from './router.js';
import { routeTable } from './routes.js';

/** Zero-dependency development HTTP adapter (Node 20+, no npm install needed). */
export function createDevServer(
  config = loadEnv(),
  repo = createRepository(config),
  storage = new LocalFileStorage({ directory: config.devSnapshot ? `${config.devSnapshot}.files` : '' }),
) {
  return createServer((req, res) => {
    const chunks = [];
    req.on('data', (chunk) => {
      chunks.push(chunk);
    });
    req.on('end', async () => {
      const result = await handleRequest({
        method: req.method,
        url: req.url,
        headers: req.headers,
        rawBody: Buffer.concat(chunks),
        ip: req.socket.remoteAddress,
        config,
        repo,
        storage,
      }, routeTable);
      res.writeHead(result.status, result.headers);
      res.end(JSON.stringify(result.body));
    });
    req.on('error', () => {
      if (!res.headersSent) res.writeHead(400, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: { code: 'VALIDATION_ERROR', message: 'Request stream error' } }));
    });
  });
}
