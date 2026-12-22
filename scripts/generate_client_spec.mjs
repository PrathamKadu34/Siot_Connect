import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const permissionsRaw = readFileSync(resolve(root, 'shared/permissions.json'), 'utf8');
const departmentsRaw = readFileSync(resolve(root, 'shared/departments.json'), 'utf8');
const permissions = JSON.parse(permissionsRaw);
const departments = JSON.parse(departmentsRaw);

const assetsDir = resolve(root, 'client/assets/shared');
mkdirSync(assetsDir, { recursive: true });
writeFileSync(resolve(assetsDir, 'permissions.json'), permissionsRaw);
writeFileSync(resolve(assetsDir, 'departments.json'), departmentsRaw);

const dartSet = (items) => items.map((p) => `      '${p}',`).join('\n');
const dart = `// GENERATED from shared/permissions.json by scripts/generate_client_spec.mjs
// Do not edit by hand. The server uses the exact same canonical specification.
import '../entities/role.dart';

abstract final class PermissionMatrix {
  static const Map<AppRole, Set<String>> permissions = {
    AppRole.admin: <String>{
${dartSet(permissions.roles.admin.permissions)}
    },
    AppRole.hod: <String>{
${dartSet(permissions.roles.hod.permissions)}
    },
    AppRole.staff: <String>{
${dartSet(permissions.roles.staff.permissions)}
    },
    AppRole.student: <String>{
${dartSet(permissions.roles.student.permissions)}
    },
  };

  static const Map<AppRole, String> scopeLevels = {
    AppRole.admin: 'global',
    AppRole.hod: 'department',
    AppRole.staff: 'assigned',
    AppRole.student: 'self',
  };

  /// Client-side navigation guard only; the server enforces all permissions.
  static bool can(AppRole role, String permission) =>
      permissions[role]?.contains(permission) ?? false;

  static String scopeOf(AppRole role) => scopeLevels[role] ?? 'self';
}
`;

const generatedDir = resolve(root, 'client/lib/domain/permissions');
mkdirSync(generatedDir, { recursive: true });
writeFileSync(resolve(generatedDir, 'permission_matrix.dart'), dart);
console.log('Generated client permission matrix and shared assets from canonical specs.');
