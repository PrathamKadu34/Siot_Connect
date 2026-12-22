import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const spec = JSON.parse(readFileSync(resolve(here, '../../../shared/departments.json'), 'utf8'));

export const INSTITUTION_NAME = spec.institution;
export const DEPARTMENTS = Object.freeze(spec.departments);
export const DEPARTMENT_CODES = Object.freeze(DEPARTMENTS.map((d) => d.code));

export function isDepartmentCode(code) {
  return DEPARTMENT_CODES.includes(code);
}

export function departmentByCode(code) {
  return DEPARTMENTS.find((d) => d.code === code) || null;
}
