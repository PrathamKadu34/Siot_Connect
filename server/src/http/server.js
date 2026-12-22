import { loadEnv } from '../config/env.js';
import { createRepository } from '../core/store/repository.js';
import { LocalFileStorage } from '../services/fileStorage.js';
import { createDevServer } from './devServer.js';

const config = loadEnv();
const repo = createRepository(config);
const storage = new LocalFileStorage({
  directory: config.devSnapshot ? `${config.devSnapshot}.files` : '',
});
const adapterArg = process.argv.find((a) => a.startsWith('--adapter='))?.split('=')[1];
const adapter = adapterArg || (config.adapter !== 'auto' ? config.adapter : 'dev');

if (adapter === 'express') {
  try {
    const { createExpressApp } = await import('./expressApp.js');
    const app = await createExpressApp(config, repo, storage);
    app.listen(config.port, () => {
      console.log(`[SIOT] Express API listening on http://localhost:${config.port} (provider=${config.dataProvider})`);
    });
  } catch (error) {
    console.error('[SIOT] Could not start Express adapter. Run `npm install` first, or use `npm start` for the zero-dependency dev server.');
    console.error(error.message);
    process.exitCode = 1;
  }
} else {
  const server = createDevServer(config, repo);
  server.listen(config.port, () => {
    console.log(`[SIOT] Dev API listening on http://localhost:${config.port} (provider=${config.dataProvider})`);
    if (!config.bootstrapToken) {
      console.log('[SIOT] Principal bootstrap disabled: set BOOTSTRAP_TOKEN in .env');
    }
  });
}
