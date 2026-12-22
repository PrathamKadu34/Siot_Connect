import { Errors } from '../../core/errors.js';

/** Zero-dependency in-memory sliding-window limiter (replace with Redis in HA prod). */
export function createRateLimiter({ windowMs = 60_000, max = 60 } = {}) {
  const hits = new Map();
  return function check(key, now = Date.now()) {
    const windowStart = now - windowMs;
    const timestamps = (hits.get(key) || []).filter((t) => t > windowStart);
    if (timestamps.length >= max) {
      hits.set(key, timestamps);
      throw Errors.rateLimited();
    }
    timestamps.push(now);
    hits.set(key, timestamps);
    if (hits.size > 10_000) {
      for (const [k, list] of hits) {
        if (list.every((t) => t <= windowStart)) hits.delete(k);
      }
    }
    return { remaining: max - timestamps.length };
  };
}
