import { mkdirSync, writeFileSync, readFileSync, existsSync } from 'node:fs';
import { join, extname } from 'node:path';
import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';

const MAX_UPLOAD_BYTES = 10 * 1024 * 1024; // 10 MB

const ALLOWED_TYPES = Object.freeze({
  pdf: { ext: '.pdf', mime: 'application/pdf', magic: (b) => b.subarray(0, 4).toString('ascii') === '%PDF' },
  png: { ext: '.png', mime: 'image/png', magic: (b) => b.subarray(0, 4).equals(Buffer.from([137, 80, 78, 71])) },
  jpg: { ext: '.jpg', mime: 'image/jpeg', magic: (b) => b.subarray(0, 3).equals(Buffer.from([255, 216, 255])) },
  txt: { ext: '.txt', mime: 'text/plain', magic: () => true },
});

/**
 * File storage abstraction. Dev implementation writes to a local directory;
 * a self-hosted MinIO/S3-compatible provider can replace it without changing services.
 */
export class LocalFileStorage {
  constructor({ directory = '' } = {}) {
    this.directory = directory;
  }

  /** Validates extension, size and magic bytes, then stores under an opaque UUID key. */
  save({ fileName, mimeType, bytes }) {
    if (!Buffer.isBuffer(bytes) || bytes.length === 0 || bytes.length > MAX_UPLOAD_BYTES) {
      throw Errors.validation('File must be between 1 byte and 10 MB', ['file']);
    }
    const ext = extname(String(fileName || '')).toLowerCase();
    const spec = Object.values(ALLOWED_TYPES).find((t) => t.ext === ext);
    if (!spec || (mimeType && mimeType !== spec.mime)) {
      throw Errors.validation('Only PDF, PNG, JPEG and TXT files are allowed', ['file']);
    }
    if (!spec.magic(bytes)) {
      throw Errors.validation('File content does not match its extension', ['file']);
    }
    const key = `${randomId('file')}${spec.ext}`;
    if (this.directory) {
      mkdirSync(this.directory, { recursive: true });
      writeFileSync(join(this.directory, key), bytes);
    }
    return {
      key,
      fileName: String(fileName).slice(0, 180),
      mimeType: spec.mime,
      sizeBytes: bytes.length,
    };
  }

  read(key) {
    if (!/^file_[a-f0-9]{32}\.(pdf|png|jpg|txt)$/.test(String(key || ''))) {
      throw Errors.validation('Invalid file key');
    }
    if (!this.directory) throw Errors.notFound('File');
    const path = join(this.directory, key);
    if (!existsSync(path)) throw Errors.notFound('File');
    return { bytes: readFileSync(path), mimeType: ALLOWED_TYPES[extname(key).slice(1)].mime };
  }
}

/** Replaceable push gateway; in-app notifications always work without external services. */
export class InAppOnlyNotificationGateway {
  async publish() {
    return { delivered: 0, channel: 'in-app' };
  }
}
