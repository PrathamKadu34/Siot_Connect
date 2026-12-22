import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const read = (rel) => readFileSync(resolve(root, rel), 'utf8').replace(/\r\n/g, '\n').trim();

const sharedPermissions = read('shared/permissions.json');
const sharedDepartments = read('shared/departments.json');
const clientPermissions = read('client/assets/shared/permissions.json');
const clientDepartments = read('client/assets/shared/departments.json');

if (sharedPermissions !== clientPermissions) {
  throw new Error('client/assets/shared/permissions.json is out of sync. Run scripts/generate_client_spec.mjs');
}
if (sharedDepartments !== clientDepartments) {
  throw new Error('client/assets/shared/departments.json is out of sync. Run scripts/generate_client_spec.mjs');
}

const spec = JSON.parse(sharedPermissions);
const dart = read('client/lib/domain/permissions/permission_matrix.dart');
for (const [role, def] of Object.entries(spec.roles)) {
  const enumName = role === 'admin' ? 'AppRole.admin'
    : role === 'hod' ? 'AppRole.hod'
    : role === 'staff' ? 'AppRole.staff' : 'AppRole.student';
  const blockRegex = new RegExp(`${enumName}: <String>\\{([\\s\\S]*?)\\}`, 'm');
  const match = dart.match(blockRegex);
  if (!match) throw new Error(`Missing generated Dart permission set for ${role}`);
  const dartPerms = [...match[1].matchAll(/'([^']+)'/g)].map((m) => m[1]).sort();
  const expected = [...def.permissions].sort();
  if (JSON.stringify(dartPerms) !== JSON.stringify(expected)) {
    throw new Error(`Dart permission matrix differs from canonical spec for ${role}`);
  }
}

const { PERMISSION_SPEC } = await import('../server/src/core/permissions.js');
if (JSON.stringify(PERMISSION_SPEC) !== JSON.stringify(spec)) {
  throw new Error('Server core loaded a different permission spec');
}

console.log('✓ Shared permission/department specs match across server, client assets and generated Dart.');
