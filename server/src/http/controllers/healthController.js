export function healthController(ctx) {
  if (ctx.method === 'GET' && ctx.path === '/health') {
    return {
      status: 'ok',
      service: 'siot-connect-2-api',
      version: '2.0.0',
      phase: 'phase-1-foundation',
      timestamp: new Date().toISOString(),
    };
  }
  if (ctx.method === 'GET' && ctx.path === '/api/v1/meta') {
    return ctx.repo.getMeta();
  }
  return null;
}
